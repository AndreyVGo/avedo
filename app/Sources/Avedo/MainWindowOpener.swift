import AppKit
import SwiftUI

/// Открывает основное окно Avedo, если владелец его закрыл. Протокол нужен,
/// чтобы маршрутизатор ссылок можно было проверить фейком без AppKit-окна.
@MainActor
protocol MainWindowOpening: AnyObject {
    /// Показывает основное окно и вызывает `completion` после того, как оно
    /// станет ключевым, — панель поиска показывается уже поверх окна.
    func open(then completion: @escaping @MainActor () -> Void)
}

/// Единственное основное окно через публичный SwiftUI `openWindow(id:)`.
/// `Window` scene, а не `WindowGroup`, поэтому повторный вызов не создаёт
/// дублей. Действие `openWindow` приходит из `RootView`; слабая ссылка на
/// окно нужна, чтобы понять, открыто ли оно ещё.
@MainActor
final class MainWindowOpener: MainWindowOpening {
    static let shared = MainWindowOpener()

    private weak var window: NSWindow?
    private var openAction: (() -> Void)?
    private var pending: [@MainActor () -> Void] = []
    private var flushWork: DispatchWorkItem?
    private var keyObserver: NSObjectProtocol?

    private init() {
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.flushIfReady() }
        }
    }

    /// `RootView` передаёт своё окно и действие `openWindow(id: "main")`.
    func attach(window: NSWindow?, open: (() -> Void)? = nil) {
        if let window { self.window = window }
        if let open { openAction = open }
        flushIfReady()
    }

    func open(then completion: @escaping @MainActor () -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        if let window, window.isVisible {
            // Открытая панель поиска уже держит key: не отбираем его у неё,
            // иначе панель закроется на resign key и мигнёт.
            if NSApp.keyWindow is SearchPanel {
                completion()
                return
            }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            if window.isKeyWindow {
                completion()
            } else {
                pending.append(completion)
                scheduleFlush()
            }
            return
        }
        pending.append(completion)
        // Если SwiftUI ещё держит NSWindow закрытым — поднимаем его напрямую,
        // а публичный openWindow(id:) служит основным путём и страховкой.
        if let window, !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        }
        if let openAction {
            openAction()
        }
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard flushWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in self?.flushIfReady(force: true) }
        }
        flushWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func flushIfReady(force: Bool = false) {
        guard !pending.isEmpty else {
            flushWork?.cancel()
            flushWork = nil
            return
        }
        guard let window, window.isVisible else {
            // Окно так и не появилось: запрос важнее, показываем панель.
            if force { flushNow() }
            return
        }
        if !window.isKeyWindow, force {
            window.makeKeyAndOrderFront(nil)
        }
        guard window.isKeyWindow || force else { return }
        flushNow()
    }

    private func flushNow() {
        guard !pending.isEmpty else { return }
        flushWork?.cancel()
        flushWork = nil
        let actions = pending
        pending.removeAll()
        for action in actions { action() }
    }
}

/// Отдаёт `NSWindow`, в котором живёт `RootView`, чтобы `MainWindowOpener`
/// знал, открыто ли основное окно.
struct WindowAccessor: NSViewRepresentable {
    var onChange: (NSWindow?) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { onChange(view.window) }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { onChange(nsView.window) }
    }
}
