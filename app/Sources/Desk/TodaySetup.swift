import AppKit
import DeskCore
import DeskData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum DeskSpacing {
    static let page: CGFloat = 20
    static let section: CGFloat = 16
    static let row: CGFloat = 8
    static let card: CGFloat = 12
}

private enum StoreDataStatus: Equatable {
    case idle
    case working(String)
    case done(String)
    case error(String)

    var text: String? {
        switch self {
        case .idle: nil
        case .working(let text), .done(let text), .error(let text): text
        }
    }

    var isError: Bool {
        if case .error = self { return true }
        return false
    }
}

struct TodayView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var showsAllDecisions = false

    private static let rightColumnWidth: CGFloat = 280
    private static let columnSpacing: CGFloat = 20

    var body: some View {
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if model.showManage || model.showProject {
                dashboard
            } else {
                hiddenQueuesPlaceholder
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .onAppear {
            model.loadDayPlan()
        }
    }

    private var hiddenQueuesPlaceholder: some View {
        DeskPlaceholder(
            title: "Очереди «Сегодня» скрыты.",
            systemImage: "eye.slash",
            message: "Включите управленческие или проектные в настройке.",
            actionTitle: "Открыть настройку"
        ) {
            model.show(section: .setup)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var priorityCards: [WorkCard] { model.todayPriorityCards() }
    private var openDecisions: [Decision] { model.todayOpenDecisions(in: .manage) }

    private var meetings: [DayPlanEntry] {
        let plan = model.dayPlan()
        return plan.isToday ? plan.meetings : []
    }

    private var unreadLetters: [DeskLetter] { model.todayUnreadLetters(limit: 3) }
    private var unreadTotal: Int { model.todayUnreadLetters(limit: .max).count }

    private var hasMainColumn: Bool {
        (model.showProject && !priorityCards.isEmpty) || (model.showManage && !openDecisions.isEmpty)
    }

    private var hasRightColumn: Bool {
        !meetings.isEmpty || !unreadLetters.isEmpty
    }

    @ViewBuilder
    private var dashboard: some View {
        if !hasMainColumn && !hasRightColumn {
            DeskPlaceholder(title: "Пока пусто.")
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if !hasRightColumn {
            mainColumn
        } else if !hasMainColumn {
            rightColumn
                .frame(maxWidth: Self.rightColumnWidth, alignment: .topLeading)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: Self.columnSpacing) {
                    mainColumn
                        .frame(minWidth: 360, idealWidth: 420, maxWidth: .infinity, alignment: .topLeading)
                    rightColumn
                        .frame(width: Self.rightColumnWidth, alignment: .topLeading)
                }
                VStack(alignment: .leading, spacing: Self.columnSpacing) {
                    mainColumn
                    rightColumn
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    @ViewBuilder
    private var mainColumn: some View {
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if model.showProject && !priorityCards.isEmpty {
                priorityPanel
            }
            if model.showManage && !openDecisions.isEmpty {
                decisionsPanel
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if !meetings.isEmpty {
                meetingsPanel
            }
            if !unreadLetters.isEmpty {
                mailPanel
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private var priorityPanel: some View {
        let cards = priorityCards
        return todayPanel(title: "Главное на сегодня", count: cards.count) {
            VStack(spacing: 0) {
                ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                    if index > 0 { Divider() }
                    priorityRow(card)
                }
            }
        }
    }

    private var decisionsPanel: some View {
        let all = openDecisions
        let shown = showsAllDecisions ? all : Array(all.prefix(2))
        let hidden = all.count - shown.count
        return todayPanel(
            title: "Ждут ответа",
            count: all.count,
            trailing: {
                if hidden > 0 {
                    Button {
                        showsAllDecisions = true
                    } label: {
                        Text(verbatim: String(format: deskLocalized("Ещё %d"), hidden))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today-decisions-more")
                }
            }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, decision in
                    if index > 0 { Divider() }
                    DecisionRow(decision: decision) {
                        model.open(decision.id)
                    }
                }
            }
        }
    }

    private var meetingsPanel: some View {
        let items = meetings
        return todayPanel(title: "Встречи", count: items.count) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider() }
                    meetingRow(entry)
                }
            }
        }
    }

    private var mailPanel: some View {
        let letters = unreadLetters
        return todayPanel(title: "Почта", count: unreadTotal) {
            VStack(spacing: 0) {
                ForEach(Array(letters.enumerated()), id: \.element.id) { index, letter in
                    if index > 0 { Divider() }
                    mailRow(letter)
                }
            }
        }
    }

    private func priorityRow(_ card: WorkCard) -> some View {
        Button {
            model.open(card.id)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: card.title)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(priorityDotColor(card))
                            .frame(width: 5, height: 5)
                        Text(LocalizedStringKey(priorityNote(card)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                Text(verbatim: "Q\(card.quadrant)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(card.title)
        .accessibilityIdentifier("today-\(card.id)")
    }

    private func meetingRow(_ entry: DayPlanEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(verbatim: entry.detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 82, alignment: .leading)
            Text(verbatim: entry.title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mailRow(_ letter: DeskLetter) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Circle()
                .fill(Color(nsColor: .systemBlue))
                .frame(width: 6, height: 6)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                mailTitle(letter)
                Text(verbatim: mailTime(letter.received))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func mailTitle(_ letter: DeskLetter) -> some View {
        let subject = letter.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = Text(verbatim: letter.sender).fontWeight(.semibold)
            + Text(verbatim: " · ")
            + Text(verbatim: subject.isEmpty ? deskLocalized("(без темы)") : subject)
        return text
            .font(.system(size: 13))
            .foregroundStyle(Color(nsColor: .labelColor))
            .multilineTextAlignment(.leading)
    }

    private func mailTime(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return String(format: deskLocalized("Сегодня, %@"), date.formatted(DeskDateText.time))
        }
        return date.formatted(DeskDateText.dateTime)
    }

    private func priorityNote(_ card: WorkCard) -> String {
        card.column == .back ? "Вернулась" : "Квадрант 1"
    }

    private func priorityDotColor(_ card: WorkCard) -> Color {
        card.column == .back ? Color(nsColor: .systemOrange) : Color(nsColor: .tertiaryLabelColor)
    }

    private func todayPanel<Trailing: View, Content: View>(
        title: String,
        count: Int,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 13, weight: .semibold))
                Text(verbatim: "\(count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer(minLength: 4)
                trailing()
            }
            .padding(.horizontal, 18)
            .padding(.top, 15)
            .padding(.bottom, 10)
            content()
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
    }

    private func todayPanel<Content: View>(
        title: String,
        count: Int,
        @ViewBuilder content: () -> Content
    ) -> some View {
        todayPanel(title: title, count: count, trailing: { EmptyView() }, content: content)
    }
}

struct DecisionRow: View {
    var decision: Decision
    var open: () -> Void

    var body: some View {
        Button {
            open()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: decision.blocked ? "exclamationmark.circle" : "questionmark.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(decision.blocked ? Color(nsColor: .systemRed) : Color(nsColor: .secondaryLabelColor))
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: decision.title)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 6) {
                        Text(verbatim: decision.kind)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(
                                Color(nsColor: .labelColor).opacity(0.06),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                        Text(verbatim: decision.id)
                            .font(.caption.monospaced())
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(decision.id)
        .accessibilityLabel(decision.title)
        .accessibilityIdentifier("decision-\(decision.id)")
    }
}

struct SetupView: View {
    @ObservedObject var model: DeskModel
    @ObservedObject var updates: AvedoUpdater
    @DeskState private var tab: SetupTab = .general
    @DeskState private var appLanguage = AppLanguage.current
    @DeskState private var showsLanguageRestart = false
    @DeskState private var argumentText = ""
    @DeskState private var shownCommandID: String?
    @DeskState private var embeddingDraft = EmbeddingDraft()
    @DeskState private var embeddingStoredKey = ""
    @DeskState private var embeddingEditing = false
    @DeskState private var embeddingPreset: EmbeddingServicePreset = .manual
    @DeskState private var embeddingAutosave: Task<Void, Never>?
    @DeskState private var embeddingProbeStatus: String?
    @DeskState private var embeddingProbeIsError = false
    @DeskState private var embeddingTesting = false
    @DeskState private var showsEmbeddingHelp = false
    @DeskState private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @DeskState private var storeDataStatus: StoreDataStatus = .idle
    @DeskState private var storeDataBusy = false
    @DeskState private var storeDataNeedsRestart = false
    @DeskState private var showsStoreRestart = false
    private let embeddingClient = EmbeddingHTTPClient()

    enum SetupTab: String, CaseIterable, Identifiable {
        case general
        case sections
        case integrations
        case notifications
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: deskLocalized("Общие")
            case .sections: deskLocalized("Разделы")
            case .integrations: deskLocalized("Интеграции")
            case .notifications: deskLocalized("Уведомления")
            case .about: deskLocalized("О Avedo")
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DeskSpacing.section) {
            Picker("Вкладка настроек", selection: $tab) {
                ForEach(SetupTab.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()
            .accessibilityIdentifier("settings-tabs")
            Divider()
            switch tab {
            case .general:
                generalTab
            case .sections:
                sectionsTab
            case .integrations:
                integrationsTab
            case .notifications:
                notificationsTab
            case .about:
                aboutTab
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .task {
            notificationStatus = await NotificationPermission.currentStatus()
        }
        .onAppear {
            showArguments(for: model.editingCommandID)
            model.loadRemindersListInfoIfNeeded()
            let embeddingKey = EmbeddingKeychain.load(provider: model.embeddingProvider)
            embeddingStoredKey = embeddingKey
            embeddingDraft = EmbeddingDraft(choice: model.embeddingChoice, apiKey: embeddingKey)
            embeddingPreset = currentEmbeddingPreset
            if !embeddingIsConfigured { embeddingEditing = true }
            model.loadEmbeddingIndexIfNeeded()
        }
        .onChange(of: model.editingCommandID) { newValue in
            showArguments(for: newValue)
        }
        .alert("Язык изменится после перезапуска", isPresented: $showsLanguageRestart) {
            Button("Перезапустить Avedo") {
                AppLanguage.relaunch()
            }
            Button("Позже", role: .cancel) {}
        }
        .alert("Данные восстановлены", isPresented: $showsStoreRestart) {
            Button("Перезапустить Avedo") {
                AppLanguage.relaunch()
            }
            Button("Позже", role: .cancel) {}
        } message: {
            Text("Данные восстановлены. Перезапустите Avedo, чтобы увидеть их.")
        }
    }

    // MARK: - Вкладка «Общие»

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: DeskSpacing.section) {
            settingsSection("Язык") {
                Picker("Язык интерфейса", selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .pickerStyle(.radioGroup)
                .accessibilityIdentifier("app-language")
                .onChange(of: appLanguage) { newValue in
                    newValue.apply()
                    showsLanguageRestart = true
                }
            }
            settingsSection("Модель эмбеддингов") {
                if embeddingFormIsOpen {
                    embeddingEditor
                } else {
                    embeddingSummary
                }
            }
            settingsSection("Команды") {
                if model.commands.isEmpty {
                    Text("Список команд пуст.")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("Строка", selection: $model.editingCommandID) {
                        ForEach(model.commands) { command in
                            Text(command.title).tag(Optional(command.id))
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("agent-command")
                    TextEditor(text: $argumentText)
                        .font(.body)
                        .frame(minHeight: 80)
                        .accessibilityLabel("Флаги команды")
                        .accessibilityIdentifier("agent-arguments")
                        .task(id: argumentText) {
                            try? await Task.sleep(for: .milliseconds(400))
                            guard !Task.isCancelled else { return }
                            model.setCommandArguments(argumentText)
                        }
                }
            }
            settingsSection("Что показывать на сегодня") {
                Toggle("Управленческие решения", isOn: $model.showManage)
                    .toggleStyle(.checkbox)
                Toggle("Проектные: вернувшиеся и квадрант 1", isOn: $model.showProject)
                    .toggleStyle(.checkbox)
                Toggle("Показывать колонку «Закрыты» на доске", isOn: $model.showClosed)
                    .toggleStyle(.checkbox)
            }
        }
    }

    // MARK: - Вкладка «Разделы»

    private var sectionsTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(DeskCore.Section.allCases.filter(\.canHide)) { section in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: sectionIcon(section))
                            .font(.system(size: 14))
                            .foregroundStyle(.secondary)
                            .frame(width: 20, height: 20)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(section.title)
                                .font(.body.weight(.medium))
                        }
                        Spacer(minLength: 12)
                        Toggle("", isOn: Binding(
                            get: { model.isSectionVisible(section) },
                            set: { model.setSectionVisible(section, $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("Показывать раздел «\(section.title)»")
                        .accessibilityIdentifier("settings-section-\(section.rawValue)")
                    }
                    .padding(.vertical, 8)
                    if section != DeskCore.Section.allCases.filter(\.canHide).last {
                        Divider()
                    }
                }
            }
            .padding(.horizontal, DeskSpacing.card)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    // MARK: - Вкладка «Интеграции»

    private var integrationsTab: some View {
        VStack(alignment: .leading, spacing: DeskSpacing.section) {
            calendarSettingsSection
            mailSettingsSection
            remindersSettingsSection
            notesSettingsSection
            spotlightSettingsSection
            mcpSettingsSection
            dataSettingsSection
        }
    }

    // MARK: - MCP

    /// Локальный MCP-сервер: тумблер, статус и два готовых JSON для клиента.
    /// Пользователь сам выбирает современный (macOS 15+) или совместимый
    /// (macOS 13+) helper; на 13–14 современный показан недоступным.
    private var mcpSettingsSection: some View {
        settingsSection("MCP") {
            Toggle("MCP-сервер", isOn: $model.mcpEnabled)
                .toggleStyle(.switch)
                .accessibilityIdentifier("mcp-enabled")
            Text(verbatim: model.mcpStatus.title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mcp-status")
            Toggle("Разрешить изменение задач", isOn: $model.mcpAllowTaskWrites)
                .toggleStyle(.switch)
                .disabled(!model.mcpEnabled)
                .accessibilityIdentifier("mcp-allow-task-writes")
            Text(
                LocalizedStringKey(
                    model.mcpEnabled && model.mcpAllowTaskWrites
                        ? "Изменение задач разрешено"
                        : "Только чтение"
                )
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("mcp-task-writes-status")
            ForEach(MCPConfiguration.Helper.allCases, id: \.self) { helper in
                mcpHelperRow(helper)
            }
        }
    }

    @ViewBuilder
    private func mcpHelperRow(_ helper: MCPConfiguration.Helper) -> some View {
        let available = helper.isAvailable(
            onMacOSMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        )
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(LocalizedStringKey(helper.titleKey))
                    .font(.callout.weight(.medium))
                Spacer(minLength: 8)
                if !available, let unavailableKey = helper.unavailableKey {
                    Text(LocalizedStringKey(unavailableKey))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier(helper.availabilityAccessibilityIdentifier)
                }
            }
            Button("Скопировать конфигурацию") {
                let json = MCPConfiguration.clientJSON(
                    bundleURL: Bundle.main.bundleURL,
                    variant: helper
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(json, forType: .string)
            }
            .buttonStyle(.bordered)
            .disabled(!available)
            .accessibilityIdentifier(helper.copyAccessibilityIdentifier)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(helper.accessibilityIdentifier)
    }

    // MARK: - Данные

    /// Резервная копия Store и восстановление из архива.
    private var dataSettingsSection: some View {
        settingsSection("Данные") {
            Text("Копия Store: задачи, проекты, люди, компании, аналитика и настройки.")
                .font(.callout)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Экспортировать копию…") {
                    exportStore()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("store-export")
                Button("Восстановить из копии…") {
                    restoreStore()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("store-restore")
                if storeDataBusy {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            .disabled(storeDataBusy || model.storeDirectory == nil)
            if let text = storeDataStatus.text {
                Text(verbatim: text)
                    .font(.callout)
                    .foregroundStyle(storeDataStatus.isError ? Color(nsColor: .systemRed) : .secondary)
                    .accessibilityIdentifier("store-status")
            }
            if storeDataNeedsRestart {
                Button("Перезапустить Avedo") {
                    AppLanguage.relaunch()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("store-restart")
            }
        }
    }

    private func exportStore() {
        guard let store = model.storeDirectory else {
            storeDataStatus = .error(deskLocalized("Папка Store не найдена."))
            return
        }
        let panel = NSSavePanel()
        panel.title = deskLocalized("Экспортировать копию")
        panel.nameFieldStringValue = StoreBackupNaming.exportName(date: Date())
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let destination = panel.url else { return }
            Task { @MainActor in
                storeDataBusy = true
                storeDataStatus = .working(deskLocalized("Экспортирую…"))
                let result = await Task.detached(priority: .userInitiated) {
                    try StoreBackupService().export(store: store, to: destination)
                }.result
                storeDataBusy = false
                switch result {
                case .success(let value):
                    storeDataStatus = .done(String(
                        format: deskLocalized("Копия сохранена: %@"),
                        value.archiveURL.lastPathComponent
                    ))
                case .failure(let error):
                    storeDataStatus = .error(storeBackupMessage(error))
                }
            }
        }
    }

    private func restoreStore() {
        guard let store = model.storeDirectory else {
            storeDataStatus = .error(deskLocalized("Папка Store не найдена."))
            return
        }
        let panel = NSOpenPanel()
        panel.title = deskLocalized("Восстановить из копии")
        panel.allowedContentTypes = [.zip]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.begin { response in
            guard response == .OK, let archive = panel.urls.first else { return }
            Task { @MainActor in
                storeDataBusy = true
                storeDataNeedsRestart = false
                storeDataStatus = .working(deskLocalized("Восстанавливаю…"))
                model.beginStoreRestore()
                let result = await Task.detached(priority: .userInitiated) {
                    try StoreBackupService().restore(from: archive, to: store)
                }.result
                storeDataBusy = false
                switch result {
                case .success:
                    if model.reloadFromStore() {
                        model.finishStoreRestore()
                        storeDataStatus = .done(deskLocalized("Данные восстановлены."))
                    } else {
                        // Модель остаётся заблокированной, чтобы старый снимок
                        // не затирал восстановленный Store до перезапуска.
                        storeDataNeedsRestart = true
                        showsStoreRestart = true
                        storeDataStatus = .done(deskLocalized("Данные восстановлены. Перезапустите Avedo."))
                    }
                case .failure(let error):
                    model.finishStoreRestore()
                    storeDataStatus = .error(storeBackupMessage(error))
                }
            }
        }
    }

    private func storeBackupMessage(_ error: Error) -> String {
        guard let error = error as? StoreBackupError else {
            return String(format: deskLocalized("Не удалось выполнить: %@"), error.localizedDescription)
        }
        switch error {
        case .storeMissing:
            return deskLocalized("Папка Store не найдена.")
        case .storeEmpty:
            return deskLocalized("Store пуст или в нём нет settings.json.")
        case .destinationInsideStore:
            return deskLocalized("Копию нельзя сохранять внутрь Store.")
        case .archiveMissing, .archiveEmpty:
            return deskLocalized("Архив не найден или пуст.")
        case .archiveTooLarge:
            return deskLocalized("Архив слишком большой.")
        case .notAZip, .manifestMissing, .manifestTooLarge, .manifestInvalid,
             .fileListMismatch, .sizeMismatch, .unsafePath, .unsupportedEntry:
            return deskLocalized("Архив повреждён или содержит чужие файлы.")
        case .invalidStore:
            return deskLocalized("Store в архиве не читается.")
        case .unsupportedSchema:
            return deskLocalized("Архив создан другой версией Avedo.")
        case .safetyCopyFailed:
            return deskLocalized("Не удалось сохранить резервную копию текущего Store.")
        case .replaceFailed(let reason):
            return String(format: deskLocalized("Не удалось заменить Store: %@"), reason)
        case .copyFailed, .archiveFailed, .extractionFailed:
            return deskLocalized("Не удалось выполнить действие с копией.")
        }
    }

    // MARK: - Spotlight в настройках

    /// Системный индекс: тумблер, короткая подпись и состояние индексации.
    private var spotlightSettingsSection: some View {
        settingsSection("Spotlight") {
            Toggle("Показывать элементы Avedo", isOn: $model.spotlightEnabled)
                .toggleStyle(.switch)
                .accessibilityIdentifier("spotlight-enabled")
            Text("Задачи, заметки и письма.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if let title = model.spotlightIndexStatus.title {
                HStack(spacing: 6) {
                    if model.spotlightIndexStatus.isBusy {
                        ProgressView()
                            .controlSize(.small)
                    }
                    Text(verbatim: title)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("spotlight-status")
            }
        }
    }

    // MARK: - Календарь в настройках

    /// Состояние календаря: подключение, причина, сводка и повторная проверка.
    private var calendarSettingsSection: some View {
        let status = model.calendarStatus
        return settingsSection("Календарь") {
            HStack(spacing: 6) {
                if status.checking {
                    ProgressView()
                        .controlSize(.small)
                }
                if status.connected {
                    Label("Календарь подключён", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Календарь не подключён", systemImage: "calendar.badge.exclamationmark")
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("settings-calendar-status")
            if let issue = status.issue {
                Text(issue.title)
                    .font(.callout.weight(.medium))
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-calendar-issue")
            }
            if status.connected {
                Text("Календари: \(status.calendars) · События: \(status.events)")
                    .font(.callout)
                    .accessibilityIdentifier("settings-calendar-summary")
                Text(status.lastLoaded.map { "Последняя загрузка: \($0.formatted(date: .abbreviated, time: .shortened))" }
                    ?? "События ещё не читали")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-calendar-last-loaded")
            }
            HStack(spacing: 8) {
                Button("Проверить снова") {
                    model.recheckCalendar()
                }
                .buttonStyle(.borderedProminent)
                .disabled(status.checking)
                .accessibilityIdentifier("settings-calendar-recheck")
                if !status.connected {
                    Button("Подключить календарь") {
                        model.connectCalendar()
                    }
                    .buttonStyle(.bordered)
                    .disabled(status.checking)
                    .accessibilityIdentifier("settings-calendar-connect")
                }
                if status.issue?.needsAccessSettings ?? false {
                    Button("Открыть настройки доступа") {
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("settings-calendar-access")
                }
                Button("Открыть Интернет-аккаунты…") {
                    openURL("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("settings-calendar-accounts")
                .help("Добавить Google, Яндекс или другой календарный аккаунт в macOS")
            }
            if status.connected {
                Button("Открыть календарь") {
                    model.show(section: .calendar)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("settings-calendar-open")
            }
        }
    }

    // MARK: - Почта в настройках

    /// Состояние почты: подключение, сводка, повторная проверка и автоматическая индексация.
    private var mailSettingsSection: some View {
        let status = model.mailStatus
        return settingsSection("Почта") {
            HStack(spacing: 6) {
                if status.checking {
                    ProgressView()
                        .controlSize(.small)
                }
                if status.connected {
                    Label("Почта подключена", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Почта не подключена", systemImage: "envelope.badge.shield.half.filled")
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("settings-mail-status")
            if let issue = status.issue {
                Text(issue.title)
                    .font(.callout.weight(.medium))
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-mail-issue")
            }
            if status.connected {
                Text("Аккаунты: \(status.accounts) · Ящики: \(status.mailboxes) · Непрочитанных: \(status.unread)")
                    .font(.callout)
                    .accessibilityIdentifier("settings-mail-summary")
                Text(status.lastLoaded.map { "Последняя загрузка: \($0.formatted(date: .abbreviated, time: .shortened))" }
                    ?? "Письма ещё не читали")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-mail-last-loaded")
            }
            HStack(spacing: 8) {
                Button("Проверить снова") {
                    model.recheckMail()
                }
                .buttonStyle(.borderedProminent)
                .disabled(status.checking)
                .accessibilityIdentifier("settings-mail-recheck")
                Button("Открыть Почту") {
                    MailApp.open()
                }
                .buttonStyle(.bordered)
                Button("Настройки автоматизации") {
                    MailApp.openAutomationSettings()
                }
                .buttonStyle(.bordered)
                Button("Открыть Интернет-аккаунты…") {
                    MailApp.openInternetAccounts()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("settings-mail-accounts")
            }
            Toggle("Индексировать письма локально", isOn: $model.mailAutoIndexEnabled)
                .toggleStyle(.switch)
                .accessibilityIdentifier("settings-mail-index")
                .help("В фоне читать тела писем текущего ящика для поиска по тексту")
            if model.isSectionVisible(.mail) {
                Button("Открыть раздел «Почта»") {
                    model.show(section: .mail)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Напоминания в настройках

    /// Список «Avedo»: где он лежит и как задачи с телефона попадают в «Разобрать».
    private var remindersSettingsSection: some View {
        settingsSection("Напоминания") {
            Label("Список «Avedo»", systemImage: "list.bullet")
                .accessibilityIdentifier("settings-reminders-list")
            if model.remindersListIsLocal {
                Label("Список локальный: на телефон он не попадёт.", systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-reminders-local")
            }
            Text("Задачи с телефона из списка «Avedo» попадают в „Разобрать“.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("settings-reminders-triage")
            Button("Открыть Напоминания") {
                SystemApp.open(bundleIdentifier: SystemApp.remindersBundleIdentifier)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings-reminders-open")
        }
    }

    // MARK: - Заметки в настройках

    private var notesSettingsSection: some View {
        settingsSection("Заметки") {
            Text("Заметки читаются из всех папок.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("settings-notes-folders")
            Text("Папка «Avedo» создаётся при создании заметки.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("settings-notes-folder")
            Button("Открыть Заметки") {
                SystemApp.open(bundleIdentifier: SystemApp.notesBundleIdentifier)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("settings-notes-open")
        }
    }

    // MARK: - Вкладка «Уведомления»

    private var notificationsTab: some View {
        VStack(alignment: .leading, spacing: DeskSpacing.section) {
            settingsSection("Уведомления") {
                Label(NotificationPermission.statusTitle(notificationStatus), systemImage: notificationStatus == .authorized ? "bell.fill" : "bell.slash")
                    .foregroundStyle(notificationStatus == .authorized ? .green : .secondary)
                    .accessibilityIdentifier("settings-notification-status")
                HStack(spacing: 8) {
                    if notificationStatus == .notDetermined {
                        Button("Запросить доступ") {
                            Task {
                                await NotificationPermission.requestIfNeeded()
                                notificationStatus = await NotificationPermission.currentStatus()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("settings-notification-request")
                    }
                    Button("Открыть настройки уведомлений") {
                        NotificationPermission.openSystemSettings()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("settings-notification-settings")
                }
            }
        }
        .task {
            notificationStatus = await NotificationPermission.currentStatus()
        }
    }

    // MARK: - Вкладка «О приложении»

    private var aboutTab: some View {
        VStack(alignment: .leading, spacing: DeskSpacing.section) {
            settingsSection("Avedo") {
                Text("Универсальный личный стол для всех должностей и личных дел: задачи, почта, календарь, заметки, файлы, проекты и контакты в одном месте.")
                Text(versionText)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                HStack(spacing: 8) {
                    Button("Показать знакомство") {
                        NotificationCenter.default.post(name: .avedoShowIntro, object: nil)
                    }
                    .buttonStyle(.bordered)
                }
            }
            if updates.isEnabled {
                updatesSection
            }
            settingsSection("Хранилище") {
                Button("Показать папку данных") {
                    openURL(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                        .appendingPathComponent("Avedo", isDirectory: true).absoluteString ?? "")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var embeddingIsConfigured: Bool {
        !model.embeddingBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.embeddingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var embeddingFormIsOpen: Bool { embeddingEditing || !embeddingIsConfigured }

    private var canBuildEmbeddingIndex: Bool { embeddingIsConfigured }

    private var embeddingSummaryTitle: String {
        let service = EmbeddingProtocol(provider: model.embeddingProvider).title
        return model.embeddingName.isEmpty ? service : "\(service) · \(model.embeddingName)"
    }

    private var embeddingSummary: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let status = embeddingProbeStatus {
                    Label(
                        embeddingProbeIsError
                            ? deskLocalized("Ошибка подключения")
                            : deskLocalized("Подключение работает"),
                        systemImage: embeddingProbeIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(embeddingProbeIsError ? Color(nsColor: .systemRed) : Color(nsColor: .systemGreen))
                    .help(status)
                    .accessibilityIdentifier("embedding-probe-badge")
                }
                Text(verbatim: embeddingSummaryTitle)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text(verbatim: model.embeddingBaseURL)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .accessibilityIdentifier("embedding-summary-address")
                Spacer(minLength: 8)
                Button("Изменить…") {
                    beginEmbeddingEditing()
                }
                .accessibilityIdentifier("embedding-edit")
            }
            embeddingProbeRow
            embeddingStatusText
            embeddingIndexRow
            embeddingIndexNotice
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("embedding-summary")
    }

    private var embeddingEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Picker("Провайдер", selection: embeddingProtocolBinding) {
                    ForEach(EmbeddingProtocol.allCases) { service in
                        Text(service.title).tag(service)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("embedding-provider")
                Picker("Заполнить из", selection: $embeddingPreset) {
                    ForEach(EmbeddingServicePreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("embedding-preset")
                .onChange(of: embeddingPreset) { preset in
                    applyEmbeddingPreset(preset)
                }
                Spacer(minLength: 8)
                if embeddingIsConfigured {
                    Button("Готово") {
                        finishEmbeddingEditing()
                    }
                    .accessibilityIdentifier("embedding-done")
                }
                Button {
                    showsEmbeddingHelp.toggle()
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.title3)
                }
                .buttonStyle(.borderless)
                .help("Как подключить модель эмбеддингов")
                .accessibilityLabel("Инструкция по подключению модели эмбеддингов")
                .accessibilityIdentifier("embedding-help")
                .popover(isPresented: $showsEmbeddingHelp, arrowEdge: .trailing) {
                    embeddingHelp
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField("Адрес сервиса", text: $embeddingDraft.baseURL)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Адрес сервиса эмбеддингов")
                    .accessibilityIdentifier("embedding-base-url")
                if let error = embeddingDraft.addressError {
                    Text(verbatim: error)
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("embedding-address-error")
                }
            }
            TextField("Модель", text: $embeddingDraft.model)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Имя модели")
                .accessibilityIdentifier("embedding-name")
            VStack(alignment: .leading, spacing: 4) {
                SecureField(
                    embeddingDraft.keyIsRequired ? "Ключ API (обязателен)" : "Ключ API (если нужен)",
                    text: $embeddingDraft.apiKey
                )
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Ключ API")
                .accessibilityIdentifier("embedding-api-key")
                if let error = embeddingDraft.keyError {
                    Text(verbatim: error)
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("embedding-key-error")
                }
            }
            embeddingProbeRow
            embeddingStatusText
            embeddingIndexRow
            embeddingIndexNotice
        }
        .onChange(of: embeddingDraft) { draft in
            if embeddingPreset != .manual {
                let matching = draft.provider == .api
                    ? EmbeddingServicePreset.matching(baseURL: draft.baseURL, model: draft.model)
                    : nil
                if matching != embeddingPreset { embeddingPreset = .manual }
            }
            scheduleEmbeddingAutosave()
        }
        .onDisappear {
            embeddingAutosave?.cancel()
            saveEmbeddingDraftIfNeeded()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("embedding-editor")
    }

    private var embeddingProbeRow: some View {
        HStack(spacing: 8) {
            Button("Проверить подключение") {
                probeEmbedding()
            }
            .buttonStyle(.bordered)
            .disabled(embeddingTesting)
            .accessibilityIdentifier("embedding-probe")
            if embeddingTesting {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var embeddingStatusText: some View {
        if let embeddingProbeStatus {
            Text(verbatim: embeddingProbeStatus)
                .font(.caption)
                .foregroundStyle(embeddingProbeIsError ? Color(nsColor: .systemRed) : Color(nsColor: .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("embedding-probe-status")
        }
    }

    @ViewBuilder
    private var embeddingIndexRow: some View {
        HStack(spacing: 8) {
            if model.embeddingIndexRunning {
                Button("Остановить") {
                    model.stopEmbeddingIndexing()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("embedding-index-stop")
                ProgressView()
                    .controlSize(.small)
                Text(String(format: deskLocalized("Индекс: %d из %d"), model.embeddingIndexDone, model.embeddingIndexTotal))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("embedding-index-progress")
            } else {
                Button(model.embeddingIndexReady ? "Обновить индекс" : "Индексировать") {
                    model.startEmbeddingIndexing()
                }
                .buttonStyle(.bordered)
                .disabled(!canBuildEmbeddingIndex)
                .help(canBuildEmbeddingIndex
                    ? "Построить смысловой индекс заметок, писем и задач"
                    : "Укажите адрес сервиса и имя модели")
                .accessibilityIdentifier("embedding-index-build")
                if model.embeddingIndexReady {
                    Text(String(format: deskLocalized("Индекс: %d"), model.embeddingIndexCount))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .accessibilityIdentifier("embedding-index-count")
                }
            }
        }
    }

    @ViewBuilder
    private var embeddingIndexNotice: some View {
        if let notice = model.embeddingIndexNotice {
            Text(verbatim: notice)
                .font(.caption)
                .foregroundStyle(Color(nsColor: .systemRed))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("embedding-index-notice")
        }
    }

    private var embeddingProtocolBinding: Binding<EmbeddingProtocol> {
        Binding(
            get: { embeddingDraft.service },
            set: { service in
                guard embeddingDraft.provider != service.provider else { return }
                embeddingDraft.provider = service.provider
                embeddingDraft.apiKey = service == .openAICompatible
                    ? EmbeddingKeychain.loadOpenAICompatibleKey()
                    : EmbeddingKeychain.load(provider: service.provider)
            }
        )
    }

    private var currentEmbeddingPreset: EmbeddingServicePreset {
        guard model.embeddingProvider == .api else { return .manual }
        return EmbeddingServicePreset.matching(
            baseURL: model.embeddingBaseURL,
            model: model.embeddingName
        ) ?? .manual
    }

    private func beginEmbeddingEditing() {
        let key = EmbeddingKeychain.load(provider: model.embeddingProvider)
        embeddingStoredKey = key
        embeddingDraft = EmbeddingDraft(choice: model.embeddingChoice, apiKey: key)
        embeddingPreset = currentEmbeddingPreset
        embeddingEditing = true
    }

    private func finishEmbeddingEditing() {
        embeddingAutosave?.cancel()
        saveEmbeddingDraftIfNeeded()
        embeddingEditing = false
        embeddingDraft = savedEmbeddingDraft()
    }

    private func savedEmbeddingDraft() -> EmbeddingDraft {
        EmbeddingDraft(choice: model.embeddingChoice, apiKey: embeddingStoredKey)
    }

    private func applyEmbeddingPreset(_ preset: EmbeddingServicePreset) {
        guard preset != .manual else { return }
        embeddingDraft.provider = preset.provider(startingFrom: embeddingDraft.provider)
        embeddingDraft.baseURL = preset.baseURL
        embeddingDraft.model = preset.model
        if preset == .openAI, embeddingDraft.trimmedAPIKey.isEmpty {
            embeddingDraft.apiKey = EmbeddingKeychain.loadOpenAICompatibleKey()
        }
    }

    private func scheduleEmbeddingAutosave() {
        embeddingAutosave?.cancel()
        guard embeddingFormIsOpen else { return }
        embeddingAutosave = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            saveEmbeddingDraftIfNeeded()
        }
    }

    private func saveEmbeddingDraftIfNeeded() {
        guard embeddingFormIsOpen else { return }
        let draft = embeddingDraft
        guard draft.needsSave(comparedTo: model.embeddingChoice, storedKey: embeddingStoredKey) else { return }
        applyEmbeddingDraft(draft)
    }

    private func applyEmbeddingDraft(_ draft: EmbeddingDraft) {
        let target = draft.choice
        let previousProvider = model.embeddingProvider
        if previousProvider != target.provider {
            model.embeddingProvider = target.provider
        }
        if model.embeddingBaseURL != target.baseURL {
            model.embeddingBaseURL = target.baseURL
        }
        if model.embeddingName != target.name {
            model.embeddingName = target.name
        }
        let key = draft.trimmedAPIKey
        let saved = EmbeddingKeychain.save(key, provider: target.provider)
        embeddingStoredKey = saved ? key : EmbeddingKeychain.load(provider: target.provider)
        embeddingProbeStatus = nil
        embeddingProbeIsError = false
        embeddingAutosave = nil
    }

    private var embeddingHelp: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Как подключить модель эмбеддингов")
                    .font(.headline)
                helpRow("OpenAI-совместимый API", "Ollama, LM Studio, OpenAI и другие сервисы отвечают на /v1/embeddings. «Заполнить из» подставляет готовые адрес и модель, а поля можно поправить вручную.")
                helpRow("Voyage AI (Anthropic)", "У Anthropic нет собственного API эмбеддингов, рекомендуется Voyage AI. Адрес: https://api.voyageai.com/v1. Модель: voyage-4-lite. Нужен ключ Voyage AI.")
                Divider()
                Text("Адрес, модель и ключ сохраняются сами через мгновение после ввода; неверный адрес не затирает сохранённое. Ключ хранится только в связке ключей macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(width: 420, alignment: .leading)
        }
        .frame(maxHeight: 420)
    }

    private func helpRow(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.callout.weight(.semibold))
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func probeEmbedding() {
        let draft = embeddingFormIsOpen ? embeddingDraft : savedEmbeddingDraft()
        if let problem = draft.addressProblem {
            embeddingProbeStatus = problem == .invalid
                ? draft.addressError
                : deskLocalized("Укажите адрес сервиса.")
            embeddingProbeIsError = true
            return
        }
        guard !draft.trimmedModel.isEmpty else {
            embeddingProbeStatus = deskLocalized("Укажите имя модели.")
            embeddingProbeIsError = true
            return
        }
        if let keyError = draft.keyError {
            embeddingProbeStatus = keyError
            embeddingProbeIsError = true
            return
        }
        embeddingTesting = true
        embeddingProbeStatus = nil
        embeddingProbeIsError = false
        let configuration = EmbeddingConfiguration(
            provider: draft.provider,
            baseURL: draft.trimmedBaseURL,
            model: draft.trimmedModel,
            apiKey: draft.trimmedAPIKey.isEmpty ? nil : draft.trimmedAPIKey
        )
        let client = embeddingClient
        Task { @MainActor in
            do {
                let result = try await client.probe(configuration: configuration)
                embeddingProbeStatus = "Подключение работает: модель \(result.model), размерность \(result.dimension), \(result.milliseconds) мс."
                embeddingProbeIsError = false
            } catch {
                embeddingProbeStatus = error.localizedDescription
                embeddingProbeIsError = true
            }
            embeddingTesting = false
        }
    }

    private func settingsSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(title))
                .font(.headline)
            content()
        }
        .padding(DeskSpacing.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
    }

    private var versionText: String {
        let version = updates.version.isEmpty ? "—" : updates.version
        return String(format: deskLocalized("Версия %@"), version)
    }

    /// Блок «Обновления»: версия, состояние, ручная проверка и автообновление.
    private var updatesSection: some View {
        settingsSection("Обновления") {
            VStack(alignment: .leading, spacing: 6) {
                Text(versionText)
                    .font(.callout.weight(.medium))
                Text(updates.statusText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings-update-status")
            }
            HStack(spacing: 8) {
                Button("Проверить обновления") {
                    updates.checkForUpdates()
                }
                .disabled(!updates.canCheckForUpdates)
                .accessibilityIdentifier("settings-update-check")
                // В автообновлении кнопок нет: готовая версия ставится при выходе.
                switch UpdatePresentation.manualAction(
                    automaticUpdates: updates.automaticUpdates,
                    phase: updates.phase
                ) {
                case .install:
                    Button("Обновить и перезапустить") {
                        updates.performPrimaryAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("settings-update-install")
                case .download:
                    Button("Обновить приложение") {
                        updates.performPrimaryAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("settings-update-download")
                case .none:
                    EmptyView()
                }
            }
            Toggle("Автообновление", isOn: $updates.automaticUpdates)
                .toggleStyle(.switch)
                .accessibilityIdentifier("settings-update-automatic")
        }
    }

    private func sectionIcon(_ section: DeskCore.Section) -> String {
        switch section {
        case .today: "sun.max"
        case .tasks: "checklist"
        case .triage: "tray"
        case .contracts: "doc.text"
        case .companies: "building.2"
        case .people: "person.2"
        case .analytics: "chart.bar"
        case .setup: "gearshape"
        case .calendar: "calendar"
        case .mail: "envelope"
        case .notes: "note.text"
        case .artifacts: "paperclip"
        }
    }

    private func openURL(_ raw: String) {
        guard let url = URL(string: raw), !raw.isEmpty else { return }
        NSWorkspace.shared.open(url)
    }

    private func showArguments(for commandID: String?) {
        guard commandID != shownCommandID else { return }
        shownCommandID = commandID
        let lines = model.commands.first { $0.id == commandID }?.arguments ?? []
        argumentText = lines.joined(separator: "\n")
    }
}
