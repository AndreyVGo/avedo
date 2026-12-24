import AppKit
import DeskCore
import DeskData
import SwiftUI
import UserNotifications

enum DeskSpacing {
    static let page: CGFloat = 20
    static let section: CGFloat = 16
    static let row: CGFloat = 8
    static let card: CGFloat = 12
}

private func column<Content: View>(_ title: String, count: Int, @ViewBuilder content: () -> Content) -> some View {
    PanelBox(title: title, count: count) {
        content()
    }
}

struct TodayView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            morningFeed
            queues
        }
    }

    private var morningFeed: some View {
        let blocks = model.morningBlocks()
        let priority = blocks.first { $0.id == "priority" }
        let closed = blocks.first { $0.id == "closed" }
        let mainTitles = (priority?.titles ?? []) + (closed?.titles ?? [])
        let rest = blocks.filter { block in
            block.id != "priority" && block.id != "closed" && !block.titles.isEmpty
        }
        let disconnected = blocks.filter { block in
            if case .disconnected = block.state { return true }
            return false
        }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Сводка на сегодня")
                    .font(.headline)
                Spacer(minLength: 8)
                Button {
                    model.refreshMorning()
                } label: {
                    Label("Обновить", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("morning-refresh")
            }
            panel(title: "Главное на сегодня", note: "") {
                if mainTitles.isEmpty {
                    Text("Срочных задач и закрытых вчера дел нет.")
                        .foregroundStyle(.secondary)
                } else {
                    blockTitles(mainTitles)
                }
            }
            .accessibilityIdentifier("morning-main")
            ForEach(rest) { block in
                panel(title: capitalized(deskLocalized(block.title)), note: block.statusText.map { capitalized(deskLocalized($0)) } ?? "") {
                    blockTitles(block.titles)
                }
                .accessibilityIdentifier("morning-\(block.id)")
            }
            if !disconnected.isEmpty {
                panel(title: "Подключите источники", note: "") {
                    HStack(spacing: 8) {
                        if disconnected.contains(where: { $0.id == "mail" }) {
                            Button("Открыть почту") { model.show(section: .mail) }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("morning-connect-mail")
                        }
                        if disconnected.contains(where: { $0.id == "meetings" }) {
                            Button("Открыть календарь") { model.show(section: .calendar) }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("morning-connect-calendar")
                        }
                        if disconnected.contains(where: { ["budgets", "unpaid", "unissued"].contains($0.id) }) {
                            Button("Открыть аналитику") { model.show(section: .analytics) }
                                .buttonStyle(.bordered)
                                .accessibilityIdentifier("morning-connect-analytics")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("morning-disconnected")
            }
        }
        .onAppear { model.openMorning() }
    }

    private func blockTitles(_ titles: [String]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                if index > 0 { Divider() }
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "circle")
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                    Text(title)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        }
    }

    private func capitalized(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    @ViewBuilder
    private var queues: some View {
        let shown = model.showManage || model.showProject || model.showMoneySection
        if !shown {
            DeskPlaceholder(
                title: "Очереди «Сегодня» скрыты.",
                systemImage: "eye.slash",
                message: "Включите управленческие, проектные или финансовые в настройке.",
                actionTitle: "Открыть настройку"
            ) {
                model.show(section: .setup)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            todayColumns
        }
    }

    private var todayColumns: some View {
        HStack(alignment: .top, spacing: 12) {
            if model.showManage {
                queue(
                    title: "Управленческие",
                    note: "",
                    decisions: model.todayDecisions(in: .manage)
                )
            }
            if model.showProject {
                projectQueue
            }
            if model.showMoneySection {
                queue(
                    title: "Финансовые",
                    note: "",
                    decisions: model.todayDecisions(in: .money)
                )
            }
        }
    }

    private var projectQueue: some View {
        panel(title: "Проектные", note: "") {
            let cards = model.todayCards()
            if cards.isEmpty {
                Text("Сейчас нет вернувшихся и срочных.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(cards.enumerated()), id: \.element.id) { index, card in
                        if index > 0 { Divider() }
                        let selected = model.screenShowsChosen(card.id, kind: .card)
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(.secondary)
                                .frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(card.column == .back ? "Вернулась" : "Квадрант 1")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                Text(card.title)
                                    .multilineTextAlignment(.leading)
                                Text(card.column.title)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                        .background(selected ? Color.accentColor.opacity(0.28) : Color.clear)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.open(card.id) }
                        .onTapGesture(count: 1) { ScreenClick.choose(card.id, kind: .card, model: model) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("today-\(card.id)")
                    }
                }
            }
        }
    }

    private func queue(title: String, note: String, decisions: [Decision]) -> some View {
        panel(title: title, note: "") {
            if decisions.isEmpty {
                Text("В этой очереди пусто.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(decisions.enumerated()), id: \.element.id) { index, decision in
                        if index > 0 { Divider() }
                        DecisionRow(
                            decision: decision,
                            answer: model.answers[decision.id],
                            open: { model.open(decision.id) }
                        )
                    }
                }
            }
        }
    }

    private func panel<Content: View>(title: String, note: String, @ViewBuilder content: () -> Content) -> some View {
        PanelBox(title: title, note: note) {
            content()
        }
    }
}

struct DecisionRow: View {
    var decision: Decision
    var answer: String?
    var open: () -> Void

    var body: some View {
        Button {
            open()
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "circle")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(answer == nil ? decision.kind : "Решено")
                        .font(.caption)
                        .foregroundStyle(decision.blocked && answer == nil ? Color.red : Color.orange)
                    Text(decision.title)
                        .multilineTextAlignment(.leading)
                    Text(answer ?? decision.id)
                        .font(.caption.monospaced())
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
        }
        .buttonStyle(.plain)
        .help(decision.id)
        .accessibilityLabel(decision.title)
        .accessibilityIdentifier("decision-\(decision.id)")
    }
}

struct SetupView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var tab: SetupTab = .general
    @DeskState private var appLanguage = AppLanguage.current
    @DeskState private var showsLanguageRestart = false
    @DeskState private var argumentText = ""
    @DeskState private var shownCommandID: String?
    @DeskState private var embeddingText = ""
    @DeskState private var embeddingBaseURLText = ""
    @DeskState private var embeddingAPIKey = ""
    @DeskState private var embeddingProbeStatus: String?
    @DeskState private var embeddingProbeIsError = false
    @DeskState private var embeddingTesting = false
    @DeskState private var showsEmbeddingHelp = false
    @DeskState private var notificationStatus: UNAuthorizationStatus = .notDetermined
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
            embeddingBaseURLText = model.embeddingBaseURL
            embeddingText = model.embeddingName
            embeddingAPIKey = EmbeddingKeychain.load(provider: model.embeddingProvider)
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
                HStack(alignment: .top, spacing: 8) {
                    Picker("Провайдер", selection: Binding(
                        get: { model.embeddingProvider },
                        set: { selectEmbeddingProvider($0) }
                    )) {
                        ForEach(EmbeddingProvider.allCases, id: \.self) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    .pickerStyle(.radioGroup)
                    .accessibilityIdentifier("embedding-provider")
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
                TextField("Адрес сервиса", text: $embeddingBaseURLText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Адрес сервиса эмбеддингов")
                    .accessibilityIdentifier("embedding-base-url")
                    .task(id: embeddingBaseURLText) {
                        let value = embeddingBaseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if value == model.embeddingBaseURL { return }
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        if value != model.embeddingBaseURL {
                            model.embeddingBaseURL = value
                        }
                    }
                    .onChange(of: model.embeddingBaseURL) { value in
                        if embeddingBaseURLText != value { embeddingBaseURLText = value }
                    }
                TextField("Модель", text: $embeddingText)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Имя модели")
                    .accessibilityIdentifier("embedding-name")
                    .task(id: embeddingText) {
                        let value = embeddingText.trimmingCharacters(in: .whitespacesAndNewlines)
                        if value == model.embeddingName { return }
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        if value != model.embeddingName {
                            model.embeddingName = value
                        }
                    }
                    .onChange(of: model.embeddingName) { value in
                        if embeddingText != value { embeddingText = value }
                    }
                if model.embeddingProvider.allowsKey {
                    SecureField(
                        model.embeddingProvider.requiresKey ? "Ключ API (обязателен)" : "Ключ API (если нужен)",
                        text: $embeddingAPIKey
                    )
                    .textFieldStyle(.roundedBorder)
                    .accessibilityLabel("Ключ API")
                    .accessibilityIdentifier("embedding-api-key")
                    HStack(spacing: 8) {
                        Button("Сохранить ключ") {
                            saveEmbeddingKey()
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("embedding-save-key")
                    }
                }
                HStack(spacing: 8) {
                    Button("Проверить подключение") {
                        probeEmbedding()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(embeddingTesting)
                    .accessibilityIdentifier("embedding-probe")
                    if embeddingTesting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                if let embeddingProbeStatus {
                    Text(embeddingProbeStatus)
                        .font(.caption)
                        .foregroundStyle(embeddingProbeIsError ? Color(nsColor: .systemRed) : Color(nsColor: .secondaryLabelColor))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("embedding-probe-status")
                }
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
                if let notice = model.embeddingIndexNotice {
                    Text(notice)
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("embedding-index-notice")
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
                Toggle("Финансовые: ставка и баланс провайдера", isOn: $model.showMoneySection)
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
            settingsSection("Хранилище") {
                Button("Показать папку данных") {
                    openURL(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                        .appendingPathComponent("Avedo", isDirectory: true).absoluteString ?? "")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func selectEmbeddingProvider(_ provider: EmbeddingProvider) {
        guard provider != model.embeddingProvider else { return }
        model.embeddingProvider = provider
        embeddingBaseURLText = ""
        model.embeddingBaseURL = ""
        embeddingText = ""
        model.embeddingName = ""
        embeddingAPIKey = EmbeddingKeychain.load(provider: provider)
        embeddingProbeStatus = nil
        embeddingProbeIsError = false
    }

    private var canBuildEmbeddingIndex: Bool {
        !model.embeddingBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.embeddingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var embeddingHelp: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Как подключить модель эмбеддингов")
                    .font(.headline)
                helpRow("Ollama", "Установите Ollama и скачайте модель: ollama pull bge-m3. Адрес: http://127.0.0.1:11434. Модель: bge-m3. Ключ не нужен.")
                helpRow("LM Studio", "Включите локальный сервер LM Studio. Адрес: http://127.0.0.1:1234/v1. Модель — как в LM Studio. Ключ нужен только если он включён.")
                helpRow("OpenAI", "Адрес: https://api.openai.com/v1. Модель: text-embedding-3-small. Нужен ключ API OpenAI.")
                helpRow("Anthropic (Voyage AI)", "У Anthropic нет собственного API эмбеддингов, рекомендуется Voyage AI. Адрес: https://api.voyageai.com/v1. Модель: voyage-4-lite. Нужен ключ Voyage AI.")
                helpRow("Другой OpenAI-совместимый API", "Укажите адрес вида https://сервер/v1, имя модели и ключ, если сервис его требует.")
                Divider()
                Text("Поля адреса и модели не заполняются автоматически — введите ваши значения. Ключ хранится только в связке ключей macOS. После ввода нажмите «Сохранить ключ» и «Проверить подключение».")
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

    private func saveEmbeddingKey() {
        let provider = model.embeddingProvider
        if EmbeddingKeychain.save(embeddingAPIKey, provider: provider) {
            embeddingProbeStatus = "Ключ сохранён в связке ключей macOS."
            embeddingProbeIsError = false
        } else {
            embeddingProbeStatus = "Не удалось сохранить ключ в связке ключей."
            embeddingProbeIsError = true
        }
    }

    private func probeEmbedding() {
        let provider = model.embeddingProvider
        let base = embeddingBaseURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        let modelName = embeddingText.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = embeddingAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else {
            embeddingProbeStatus = "Укажите адрес сервиса."
            embeddingProbeIsError = true
            return
        }
        guard !modelName.isEmpty else {
            embeddingProbeStatus = "Укажите имя модели."
            embeddingProbeIsError = true
            return
        }
        if provider.requiresKey && key.isEmpty {
            embeddingProbeStatus = "Для выбранного провайдера нужен ключ API."
            embeddingProbeIsError = true
            return
        }
        if provider.allowsKey, !key.isEmpty {
            _ = EmbeddingKeychain.save(key, provider: provider)
        }
        model.embeddingBaseURL = base
        model.embeddingName = modelName
        embeddingTesting = true
        embeddingProbeStatus = nil
        embeddingProbeIsError = false
        let configuration = EmbeddingConfiguration(
            provider: provider,
            baseURL: base,
            model: modelName,
            apiKey: key.isEmpty ? nil : key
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
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        return deskLocalized("Версия \(version)")
    }

    private func sectionIcon(_ section: DeskCore.Section) -> String {
        switch section {
        case .today: "sun.max"
        case .tasks: "checklist"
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

struct AnalyticsView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        let hoursLine = model.hoursLine
        let costLine = model.costLine
        let marginLine = model.marginLine
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                column("Сводка", count: WindowCounts.analyticsSummaryRows) {
                    metric("Проект", value: "—", detail: "номер не подключён")
                    metric("Факт, часы", value: hoursLine.value, detail: hoursLine.detail)
                    metric("По ставкам проекта", value: costLine.value, detail: costLine.detail)
                    metric("Разница ставок", value: marginLine.value, detail: marginLine.detail)
                }
                column("Ставка и часы", count: WindowCounts.analyticsRateRows) {
                    rateField("Ставка заказчика", text: $model.clientDraft, prompt: "Заказчик, ₽/ч")
                    rateField("Внутренняя ставка", text: $model.internalDraft, prompt: "Внутренняя, ₽/ч")
                    rateField("Часы за период", text: $model.hoursDraft, prompt: "Часы за период")
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Специалист")
                            Text("Разработка · исполнитель")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                column("Эпики", count: WindowCounts.analyticsEpicRows) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "circle")
                            .foregroundStyle(.secondary)
                        Text(costLine.value == Money.notCalculated
                            ? "Ставка не задана, поэтому сумма по эпикам не рассчитана."
                            : "Часы по эпикам не подтянуты: синхронизации нет. Сейчас виден только вписанный итог.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func metric(_ caption: String, value: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: value == Money.notCalculated || value == "—" ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(caption): \(value). \(detail)")
    }

    private func rateField(_ label: String, text: Binding<String>, prompt: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "circle" : "checkmark.circle.fill")
                .foregroundStyle(.secondary)
            TextField(prompt, text: text)
                .accessibilityLabel(label)
        }
    }
}
