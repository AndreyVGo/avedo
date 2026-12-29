import AppKit
import DeskCore
import DeskData
import QuartzCore
import SwiftUI
import UserNotifications

extension Notification.Name {
    /// Открытие панели глобального поиска по `⌘K` и из шапки.
    static let avedoFocusSearch = Notification.Name("avedo.focusSearch")
    /// Повторно открыть короткое знакомство из настроек.
    static let avedoShowIntro = Notification.Name("avedo.showIntro")
    static let avedoOpenSettingsSections = Notification.Name("avedo.openSettingsSections")
}

final class DeskNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = DeskNotificationDelegate()

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor
final class DeskAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: DeskModel?
    let spotlightRouter = SpotlightDeepLinkRouter()
    let spotlightIndexer = SpotlightIndexer(index: CoreSpotlightIndex())
    let mcpController = AvedoMCPController()

    override init() {
        super.init()
        // Любой вход — URL, Siri, Spotlight — сначала поднимает основное окно,
        // и только после этого панель или элемент получают управление.
        SearchRequestBridge.shared.activate = { completion in
            MainWindowOpener.shared.open(then: completion)
        }
    }

    /// Spotlight присылает элемент как `CSSearchableItemActionType` с
    /// идентификатором в `userInfo`; модель может быть ещё не готова —
    /// маршрутизатор поставит ссылку в очередь.
    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([NSUserActivityRestoring]) -> Void
    ) -> Bool {
        spotlightRouter.handle(userActivity)
    }

    /// Ссылка `avedo://search?q=...` из Shortcuts/браузера уходит в мост
    /// поиска, а `avedo://open?kind=...&id=...` — в маршрутизатор открытия;
    /// всё это ждёт готовности модели. Чужие ссылки игнорируются.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if let query = SearchURL.query(from: url) {
                // Основное окно открывает и активирует мост перед выдачей запроса:
                // панель не должна появиться раньше окна и потерять key.
                SearchRequestBridge.shared.submit(query)
            } else if let link = GlobalLink(url: url) {
                spotlightRouter.handle(link)
            }
        }
    }

    /// Выход дописывает индекс почты. Подготовленное автообновление ставит
    /// установщик Sparkle: он ждёт завершения процесса, а выход до готовности
    /// обновления ничего не устанавливает и не перезапускает приложение.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        mcpController.stop()
        guard let model, model.mailIndexNeedsFlush else { return .terminateNow }
        if model.mailIndexRunning {
            model.stopMailIndexing()
        }
        Task { @MainActor in
            await model.flushMailIndex()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@main
struct DeskApp: App {
    @NSApplicationDelegateAdaptor(DeskAppDelegate.self) private var appDelegate
    @StateObject private var model = DeskApp.makeModel()
    @StateObject private var updates = AvedoUpdater()
    @StateObject private var searchPanel = SearchPanelController()

    @MainActor
    private static func makeModel() -> DeskModel {
        AppLanguage.prepareForLaunch()
        let arguments = Array(CommandLine.arguments.dropFirst())
        let executable = URL(fileURLWithPath: CommandLine.arguments[0])
        guard let directory = FileDeskStore.resolve(arguments: arguments, executable: executable) else {
            return DeskModel.missingStore(arguments: arguments)
        }
        let model = DeskModel.opening(
            store: FileDeskStore(directory: directory),
            arguments: arguments
        )
        if let root = PersonalMemory.resolve(arguments: arguments) {
            model.use(FolderMemoryStore(root: root))
        }
        if let executable = ChannelExecutable.resolved() {
            model.use(CommandChannelStore(executable: executable))
        }
        model.use(EventKitCalendarStore())
        model.use(EventKitRemindersStore())
        model.use(ContactsStore())
        if !arguments.contains("--render-dir") {
            model.migrateContactsVendorCompaniesIfNeeded()
        }
        model.use(MailScriptStore())
        model.use(NotesScriptStore())
        model.use(HTTPEmbeddingCalculator())
        if !arguments.contains("--render-dir") {
            model.startEmbeddingBackgroundUpdates()
        }
        observeRemindersActivation(for: model)
        model.useArtifacts(SpotlightArtifactSearch())
        UNUserNotificationCenter.current().delegate = DeskNotificationDelegate.shared
        Task {
            await NotificationPermission.requestIfNeeded()
        }
        let hasNavigationArgument = arguments.contains("--section")
            || arguments.contains("--layout")
            || arguments.contains("--card")
        if !hasNavigationArgument && !arguments.contains("--render-dir") {
            model.startOnToday()
        }
        DeskPerf.mark("model.ready")
        return model
    }

    /// Возврат в приложение и уход в фон: активация окна запускает
    /// автосинхронизацию «Напоминаний» с троттлингом в модели.
    @MainActor
    private static func observeRemindersActivation(for model: DeskModel) {
        let center = NotificationCenter.default
        center.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            Task { @MainActor in
                model?.notifyRemindersAppBecameActive()
                model?.notifyContactsAppBecameActive()
                model?.notifyCalendarAppBecameActive()
                model?.notifyEmbeddingBackgroundActivation()
            }
        }
        center.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            Task { @MainActor in
                model?.notifyRemindersAppResignedActive()
                model?.notifyContactsAppResignedActive()
            }
        }
    }

    var body: some Scene {
        Window("Avedo", id: "main") {
            RootView(model: model, updates: updates)
                .frame(minWidth: 1100, minHeight: 680)
                .overlay(alignment: .topLeading) {
                    if DeskPerf.enabled {
                        FirstFrameProbe()
                            .frame(width: 1, height: 1)
                            .allowsHitTesting(false)
                    }
                }
                .onAppear {
                    DeskPerf.mark("window.appear")
                    appDelegate.model = model
                    searchPanel.attach(model: model)
                    SearchRequestBridge.shared.attach { query in
                        searchPanel.show(query: query)
                    }
                    appDelegate.spotlightRouter.attach(model: model)
                    if !CommandLine.arguments.contains("--render-dir") {
                        appDelegate.spotlightIndexer.attach(model: model)
                        appDelegate.mcpController.attach(model: model)
                    }
                    DeskRender.writeIfRequested()
                    updates.start()
                    if !CommandLine.arguments.contains("--render-dir") {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            model.prefetchMail()
                        }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(600))
                            model.prefetchAnalytics()
                        }
                    }
                }
        }
        .defaultSize(width: 1280, height: 800)
        .handlesExternalEvents(matching: [])
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Проверить обновления…") {
                    updates.checkForUpdates()
                }
                .disabled(!updates.canCheckForUpdates)
            }
            CommandGroup(replacing: .undoRedo) {
                Button("Отменить") { model.undo() }
                    .keyboardShortcut("z", modifiers: .command)
                    .disabled(!model.canUndo)
                    .help("Вернуть прошлое изменение задач, дерева, людей или решения")
            }
            CommandGroup(after: .textEditing) {
                Button("Выделить все") { model.selectAllVisible() }
                    .keyboardShortcut("a", modifiers: .command)
                    .disabled(model.screenSelection.kind == nil && model.mainScreenKind == nil)
                Button("Снять выделение") { model.clearScreenSelection() }
                    .disabled(model.screenSelection.isEmpty)
            }
            CommandMenu("Раздел") {
                Button("Найти") {
                    NotificationCenter.default.post(name: .avedoFocusSearch, object: nil)
                }
                .keyboardShortcut("k", modifiers: .command)
                Divider()
                Button("Сегодня") { model.show(section: .today) }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Задачи") { model.show(section: .tasks) }
                    .keyboardShortcut("2", modifiers: .command)
                    .disabled(!model.isSectionVisible(.tasks))
                Button("Разобрать") { model.show(section: .triage) }
                    .keyboardShortcut("0", modifiers: .command)
                    .disabled(!model.isSectionVisible(.triage))
                Button("Проекты") { model.show(section: .contracts) }
                    .disabled(!model.isSectionVisible(.contracts))
                Button("Компании") { model.show(section: .companies) }
                    .disabled(!model.isSectionVisible(.companies))
                Button("Контакты") { model.show(section: .people) }
                    .disabled(!model.isSectionVisible(.people))
                Button("Статистика") { model.show(section: .analytics) }
                    .keyboardShortcut("3", modifiers: .command)
                    .disabled(!model.isSectionVisible(.analytics))
                Button("Настройки") { model.show(section: .setup) }
                    .keyboardShortcut("4", modifiers: .command)
                Button("Календарь") { model.show(section: .calendar) }
                    .keyboardShortcut("5", modifiers: .command)
                    .disabled(!model.isSectionVisible(.calendar))
                Button("Почта") { model.show(section: .mail) }
                    .keyboardShortcut("6", modifiers: .command)
                    .disabled(!model.isSectionVisible(.mail))
                Button("Заметки") { model.show(section: .notes) }
                    .keyboardShortcut("8", modifiers: .command)
                    .disabled(!model.isSectionVisible(.notes))
                Button("Артефакты") { model.show(section: .artifacts) }
                    .keyboardShortcut("9", modifiers: .command)
                    .disabled(!model.isSectionVisible(.artifacts))
                Divider()
                Button("Дерево задач") { model.show(layout: .tree) }
                .keyboardShortcut("7", modifiers: .command)
                .disabled(!model.isSectionVisible(.tasks))
                Button("Доска") { model.show(layout: .board) }
                    .disabled(!model.isSectionVisible(.tasks))
                Button("Матрица") { model.show(layout: .matrix) }
                    .disabled(!model.isSectionVisible(.tasks))
            }
        }
        WindowGroup(id: "task", for: String.self) { $cardID in
            TaskWindowHost(model: model, cardID: $cardID)
        }
        .defaultSize(width: 640, height: 560)
    }
}

/// Отмечает первый реально отрисованный кадр окна (а не onAppear представления).
private struct FirstFrameProbe: NSViewRepresentable {
    final class ProbeView: NSView {
        private var fired = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, !fired else { return }
            DispatchQueue.main.async { [weak self] in
                self?.needsDisplay = true
            }
        }

        override func draw(_ dirtyRect: NSRect) {
            guard !fired else {
                super.draw(dirtyRect)
                return
            }
            fired = true
            let size = window?.frame.size ?? .zero
            DeskPerf.mark("frame.presented \(Int(size.width))x\(Int(size.height))")
            super.draw(dirtyRect)
        }
    }

    func makeNSView(context: Context) -> ProbeView {
        ProbeView(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
    }

    func updateNSView(_ nsView: ProbeView, context: Context) {}
}
