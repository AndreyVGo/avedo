import AppKit
import Combine
import AvedoCore
import SwiftUI

/// Одна панель поиска на приложение: создаётся при первом открытии и дальше
/// только показывается и скрывается. Панель не забирает активацию приложения,
/// пока владелец не откроет результат.
@MainActor
final class SearchPanelController: NSObject, ObservableObject {
    static let width: CGFloat = 680

    private weak var model: AvedoModel?
    private var session: GlobalSearchSession?
    /// Запрос из Siri/Shortcuts/URL, пришедший до готовности модели.
    private var pendingQuery: String?
    private var panel: SearchPanel?
    private var keyMonitor: Any?
    private var observer: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        observer = NotificationCenter.default.addObserver(
            forName: .avedoFocusSearch,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.show() }
        }
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }

    func attach(model: AvedoModel) {
        self.model = model
        session?.attach(model: model)
        if let query = pendingQuery {
            pendingQuery = nil
            show(query: query)
        }
    }

    /// Открывает панель; `query` подставляется в поле (пустая строка — пустое поле).
    /// Если модели ещё нет, запрос ждёт `attach(model:)`. Мост из URL/Siri уже
    /// открыл и активировал основное окно, а по `⌘K` оно и так открыто, поэтому
    /// панель получает key и не закрывается на resign.
    func show(query: String? = nil) {
        guard let model else {
            if let query { pendingQuery = query }
            return
        }
        let session: GlobalSearchSession
        if let current = self.session {
            current.attach(model: model)
            session = current
        } else {
            session = GlobalSearchSession(model: model)
            self.session = session
            observe(session)
        }
        let panel = self.panel ?? makePanel(session: session)
        self.panel = panel
        position(panel, height: preferredHeight(session: session))

        panel.makeKeyAndOrderFront(nil)
        installMonitor()
        session.begin()
        if let query {
            session.query = query
        }
    }

    func hide() {
        removeMonitor()
        session?.cancel()
        panel?.orderOut(nil)
    }

    // MARK: - Панель

    private func makePanel(session: GlobalSearchSession) -> SearchPanel {
        let panel = SearchPanel(
            contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 120),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.animationBehavior = .none
        panel.isMovable = false
        panel.delegate = self

        let content = GlobalSearchPanelView(
            session: session,
            onOpen: { [weak self] hit in self?.open(hit) },
            onCopyLink: { [weak self] hit in self?.copyLink(hit) },
            onCreateTask: { [weak self] in self?.createTaskFromQuery() },
            onClose: { [weak self] in self?.hide() }
        )
        let hosting = NSHostingView(rootView: content)
        hosting.autoresizingMask = [.width, .height]

        let effect = NSVisualEffectView(
            frame: NSRect(x: 0, y: 0, width: Self.width, height: 120)
        )
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 16
        effect.layer?.masksToBounds = true
        effect.autoresizingMask = [.width, .height]
        hosting.frame = effect.bounds
        effect.addSubview(hosting)
        panel.contentView = effect
        return panel
    }

    private func observe(_ session: GlobalSearchSession) {
        session.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self, weak session] in
                guard let self, let session, let panel = self.panel, panel.isVisible else { return }
                self.resize(panel, height: self.preferredHeight(session: session))
            }
            .store(in: &cancellables)
    }

    /// Высота панели считается по фактическим строкам и секциям без запаса
    /// под списком; при большом числе результатов панель упирается в 520 и скроллится.
    private func preferredHeight(session: GlobalSearchSession) -> CGFloat {
        let header: CGFloat = 52
        let rows = session.groups.reduce(0) { $0 + $1.hits.count }
        let notice: CGFloat = session.notice == nil ? 0 : 42
        guard rows > 0 else { return 104 + notice }
        let headers = CGFloat(session.groups.count) * 28
        return min(520, header + headers + CGFloat(rows) * 48 + notice + 8)
    }

    private func position(_ panel: NSPanel, height: CGFloat) {
        guard let screen = screenForPanel() else { return }
        let visible = screen.visibleFrame
        let width = Self.width
        let clamped = min(max(106, height), 520)
        let x = visible.midX - width / 2
        let topInset = max(80, visible.height * 0.16)
        let top = visible.maxY - topInset
        let y = max(visible.minY + 16, top - clamped)
        panel.setFrame(NSRect(x: x, y: y, width: width, height: clamped), display: true)
    }

    private func resize(_ panel: NSPanel, height: CGFloat) {
        let clamped = min(max(106, height), 520)
        guard abs(panel.frame.height - clamped) > 1 else { return }
        var frame = panel.frame
        let top = frame.maxY
        frame.size.height = clamped
        frame.origin.y = top - clamped
        panel.setFrame(frame, display: true, animate: false)
    }

    private func screenForPanel() -> NSScreen? {
        if let screen = NSApp.keyWindow?.screen { return screen }
        if let screen = NSApp.mainWindow?.screen { return screen }
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    // MARK: - Клавиатура и открытие

    private func installMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isKeyWindow else { return event }
            switch event.keyCode {
            case 53: // Esc
                self.hide()
                return nil
            case 125: // ↓
                self.session?.moveSelection(1)
                return nil
            case 126: // ↑
                self.session?.moveSelection(-1)
                return nil
            case 36, 76: // Return, Enter
                if let hit = self.session?.selectedHit {
                    self.open(hit)
                }
                return nil
            case 8: // ⌘C — глубокая ссылка выбранной строки
                let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                guard modifiers.contains(.command),
                      !modifiers.contains(.option),
                      !modifiers.contains(.control),
                      !self.isEditingSelectedText(in: panel),
                      let hit = self.session?.selectedHit else {
                    return event
                }
                self.copyLink(hit)
                return nil
            default:
                return event
            }
        }
    }

    /// Пока в поле поиска выделен текст, ⌘C копирует его обычным путём,
    /// а не ссылку выбранной строки.
    private func isEditingSelectedText(in panel: NSPanel) -> Bool {
        guard let textView = panel.firstResponder as? NSTextView else { return false }
        return textView.selectedRange().length > 0
    }

    private func copyLink(_ hit: GlobalSearchHit) {
        guard let link = GlobalLink(hit: hit) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(link.absoluteString, forType: .string)
    }

    private func createTaskFromQuery() {
        guard let session, session.createTaskFromQuery() != nil else { return }
        hide()
        NSApp.activate(ignoringOtherApps: true)
    }

    private func removeMonitor() {
        guard let keyMonitor else { return }
        NSEvent.removeMonitor(keyMonitor)
        self.keyMonitor = nil
    }

    private func open(_ hit: GlobalSearchHit) {
        guard let session else { return }
        hide()
        NSApp.activate(ignoringOtherApps: true)
        session.open(hit)
    }
}

extension SearchPanelController: NSWindowDelegate {
    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSPanel === panel else { return }
        hide()
    }
}

/// Панель, которая умеет становиться клавиатурным окном, не активируя приложение.
final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - Содержимое панели

private struct GlobalSearchPanelView: View {
    @ObservedObject var session: GlobalSearchSession
    var onOpen: (GlobalSearchHit) -> Void
    var onCopyLink: (GlobalSearchHit) -> Void
    var onCreateTask: () -> Void
    var onClose: () -> Void

    @FocusState private var focused: Bool

    private var trimmedQuery: String {
        session.query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            if let notice = session.notice, !trimmedQuery.isEmpty {
                Divider()
                Text(verbatim: notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("search-panel-semantic-notice")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("search-panel")
        .onAppear { focused = true }
        .onChange(of: session.focusToken) { _ in
            focused = false
            Task { @MainActor in focused = true }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.secondary)
            TextField("Поиск…", text: $session.query)
                .textFieldStyle(.plain)
                .font(.system(size: 19))
                .focused($focused)
                .onSubmit {
                    if let hit = session.selectedHit { onOpen(hit) }
                }
                .accessibilityIdentifier("search-panel-field")
            if session.phase == .loading || session.semanticPending {
                ProgressView()
                    .controlSize(.small)
            }
            Button("Создать задачу") {
                onCreateTask()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(trimmedQuery.isEmpty)
            .accessibilityIdentifier("search-panel-create-task")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private var content: some View {
        if trimmedQuery.isEmpty {
            placeholder("Введите запрос.")
        } else if session.groups.isEmpty {
            if session.phase == .loading {
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                placeholder("Ничего не найдено.")
            }
        } else {
            results
        }
    }

    private func placeholder(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("search-panel-empty")
    }

    private var results: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(session.groups) { group in
                        groupHeader(group)
                        ForEach(group.hits) { hit in
                            row(hit)
                        }
                    }
                }
                .padding(.bottom, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: session.keyboardMove) { _ in
                guard let hit = session.selectedHit else { return }
                withAnimation(.easeOut(duration: 0.1)) {
                    proxy.scrollTo(hit.id, anchor: .center)
                }
            }
        }
    }

    private func groupHeader(_ group: GlobalSearchGroup) -> some View {
        HStack(spacing: 6) {
            Text(group.kind.groupTitle)
            Text("\(group.hits.count)")
                .monospacedDigit()
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ hit: GlobalSearchHit) -> some View {
        let selected = session.selectedHit?.id == hit.id
        return Button {
            onOpen(hit)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: symbol(hit.kind))
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(hit.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if !hit.excerpt.isEmpty {
                        Text(hit.excerpt)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                Text(meta(hit))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .contextMenu {
            Button("Скопировать ссылку") {
                onCopyLink(hit)
            }
            .accessibilityIdentifier("search-panel-copy-link")
            Button("Создать задачу") {
                onCreateTask()
            }
            .disabled(trimmedQuery.isEmpty)
            .accessibilityIdentifier("search-panel-create-task-menu")
        }
        .onHover { inside in
            if inside { session.select(hit) }
        }
        .id(hit.id)
        .accessibilityIdentifier("search-panel-hit-\(hit.kind.rawValue)")
    }

    private func meta(_ hit: GlobalSearchHit) -> String {
        guard hit.semantic else { return hit.kind.itemTitle }
        return "\(hit.kind.itemTitle) · \(deskLocalized("Смысл"))"
    }

    private func symbol(_ kind: GlobalSearchKind) -> String {
        switch kind {
        case .task: "checklist"
        case .project: "folder"
        case .note: "note.text"
        case .mail: "envelope"
        case .company: "building.2"
        case .person: "person"
        case .decision: "questionmark.circle"
        }
    }
}
