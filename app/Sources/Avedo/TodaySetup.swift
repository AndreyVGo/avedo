import AppKit
import AvedoCore
import AvedoData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

enum AvedoSpacing {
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

private struct TodayWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 660
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct TodayView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var showsAllDecisions = false
    @AvedoState private var showsAllPriority = false
    @State private var hasWideLayout = true

    private static let rightColumnWidth: CGFloat = 280
    private static let columnSpacing: CGFloat = 20
    private static let priorityLimit = 8

    var body: some View {
        let priority = model.showProject ? model.todayPriorityCards() : []
        let decisions = model.showManage ? model.todayOpenDecisions(in: .manage) : []
        let meetings = self.meetings
        let letters = model.todayUnreadLetters(limit: 3)
        let unreadTotal = letters.isEmpty ? 0 : model.todayUnreadLetters(limit: .max).count
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if model.showManage || model.showProject {
                dashboard(
                    priority: priority,
                    decisions: decisions,
                    meetings: meetings,
                    letters: letters,
                    unreadTotal: unreadTotal
                )
            } else {
                hiddenQueuesPlaceholder
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: TodayWidthPreferenceKey.self, value: proxy.size.width)
            }
        )
        .onPreferenceChange(TodayWidthPreferenceKey.self) { width in
            let wide = width >= 360 + Self.columnSpacing + Self.rightColumnWidth
            if wide != hasWideLayout { hasWideLayout = wide }
        }
        .onAppear {
            model.loadDayPlan()
        }
    }

    private var hiddenQueuesPlaceholder: some View {
        AvedoPlaceholder(
            title: "Очереди «Сегодня» скрыты.",
            systemImage: "eye.slash",
            message: "Включите управленческие или проектные в настройке.",
            actionTitle: "Открыть настройку"
        ) {
            model.show(section: .setup)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var meetings: [DayPlanEntry] {
        model.todayMeetingEntries()
    }

    private func dashboard(
        priority: [WorkCard],
        decisions: [Decision],
        meetings: [DayPlanEntry],
        letters: [AvedoLetter],
        unreadTotal: Int
    ) -> some View {
        let hasMain = (model.showProject && !priority.isEmpty) || (model.showManage && !decisions.isEmpty)
        let hasRight = !meetings.isEmpty || !letters.isEmpty
        return Group {
            if !hasMain && !hasRight {
                AvedoPlaceholder(title: "Пока пусто.")
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if !hasRight {
                mainColumn(priority: priority, decisions: decisions)
            } else if !hasMain {
                rightColumn(meetings: meetings, letters: letters, unreadTotal: unreadTotal)
                    .frame(width: Self.rightColumnWidth, alignment: .topLeading)
            } else if hasWideLayout {
                HStack(alignment: .top, spacing: Self.columnSpacing) {
                    mainColumn(priority: priority, decisions: decisions)
                        .frame(minWidth: 360, idealWidth: 420, maxWidth: .infinity, alignment: .topLeading)
                    rightColumn(meetings: meetings, letters: letters, unreadTotal: unreadTotal)
                        .frame(width: Self.rightColumnWidth, alignment: .topLeading)
                }
            } else {
                VStack(alignment: .leading, spacing: Self.columnSpacing) {
                    mainColumn(priority: priority, decisions: decisions)
                    rightColumn(meetings: meetings, letters: letters, unreadTotal: unreadTotal)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
    }

    @ViewBuilder
    private func mainColumn(priority: [WorkCard], decisions: [Decision]) -> some View {
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if model.showProject && !priority.isEmpty {
                priorityPanel(priority)
            }
            if model.showManage && !decisions.isEmpty {
                decisionsPanel(decisions)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func rightColumn(meetings: [DayPlanEntry], letters: [AvedoLetter], unreadTotal: Int) -> some View {
        VStack(alignment: .leading, spacing: Self.columnSpacing) {
            if !meetings.isEmpty {
                meetingsPanel(meetings)
            }
            if !letters.isEmpty {
                mailPanel(letters, unreadTotal: unreadTotal)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func priorityPanel(_ cards: [WorkCard]) -> some View {
        let shown = showsAllPriority ? cards : Array(cards.prefix(Self.priorityLimit))
        let hidden = cards.count - shown.count
        return todayPanel(
            title: "Главное на сегодня",
            count: cards.count,
            trailing: {
                if hidden > 0 {
                    Button {
                        showsAllPriority = true
                    } label: {
                        Text(verbatim: String(format: deskLocalized("Ещё %d"), hidden))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today-priority-more")
                }
            }
        ) {
            VStack(spacing: 0) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, card in
                    if index > 0 { Divider() }
                    priorityRow(card)
                }
            }
        }
    }

    private func decisionsPanel(_ all: [Decision]) -> some View {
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

    private func meetingsPanel(_ items: [DayPlanEntry]) -> some View {
        todayPanel(title: "Встречи", count: items.count) {
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 { Divider() }
                    meetingRow(entry)
                }
            }
        }
    }

    private func mailPanel(_ letters: [AvedoLetter], unreadTotal: Int) -> some View {
        todayPanel(title: "Почта", count: unreadTotal) {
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

    private func mailRow(_ letter: AvedoLetter) -> some View {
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

    private func mailTitle(_ letter: AvedoLetter) -> some View {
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
            return String(format: deskLocalized("Сегодня, %@"), date.formatted(AvedoDateText.time))
        }
        return date.formatted(AvedoDateText.dateTime)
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
    @ObservedObject var model: AvedoModel
    @ObservedObject var updates: AvedoUpdater
    @Binding var category: SetupCategory
    @AvedoState private var appLanguage = AppLanguage.current
    @AvedoState private var showsLanguageRestart = false
    @AvedoState private var argumentText = ""
    @AvedoState private var shownCommandID: String?
    @AvedoState private var embeddingDraft = EmbeddingDraft()
    @AvedoState private var embeddingStoredKey = ""
    @AvedoState private var embeddingEditing = false
    @AvedoState private var embeddingPreset: EmbeddingServicePreset = .manual
    @AvedoState private var embeddingAutosave: Task<Void, Never>?
    @AvedoState private var embeddingProbeStatus: String?
    @AvedoState private var embeddingProbeIsError = false
    @AvedoState private var embeddingTesting = false
    @AvedoState private var showsEmbeddingHelp = false
    @AvedoState private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @AvedoState private var storeDataStatus: StoreDataStatus = .idle
    @AvedoState private var storeDataBusy = false
    @AvedoState private var storeDataNeedsRestart = false
    @AvedoState private var showsStoreRestart = false
    private let embeddingClient = EmbeddingHTTPClient()

    enum SetupCategory: String, CaseIterable, Identifiable {
        case general
        case integrations
        case search
        case sections
        case notifications
        case data
        case about

        var id: String { rawValue }

        var title: String {
            switch self {
            case .general: deskLocalized("Основное")
            case .integrations: deskLocalized("Интеграции")
            case .search: deskLocalized("Поиск и ИИ")
            case .sections: deskLocalized("Разделы")
            case .notifications: deskLocalized("Уведомления")
            case .data: deskLocalized("Данные")
            case .about: deskLocalized("О Avedo")
            }
        }

        var symbol: String {
            switch self {
            case .general: "slider.horizontal.3"
            case .integrations: "puzzlepiece.extension"
            case .search: "sparkles"
            case .sections: "list.bullet"
            case .notifications: "bell"
            case .data: "internaldrive"
            case .about: "info.circle"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            settingsCategoryNav
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Настройки")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(.primary)
                        .padding(.bottom, 22)
                    switch category {
                    case .general:
                        generalTab
                    case .integrations:
                        integrationsTab
                    case .search:
                        searchTab
                    case .sections:
                        sectionsTab
                    case .notifications:
                        notificationsTab
                    case .data:
                        dataTab
                    case .about:
                        aboutTab
                    }
                }
                .padding(.top, 26)
                .padding(.leading, 34)
                .padding(.trailing, 36)
                .padding(.bottom, 40)
                .frame(maxWidth: 650, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    // MARK: - Навигация настроек

    private var settingsCategoryNav: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Настройки")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 10)
                .padding(.bottom, 7)
            ForEach(SetupCategory.allCases) { item in
                Button {
                    category = item
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 16, height: 16)
                        Text(verbatim: item.title)
                            .font(.system(size: 13, weight: category == item ? .semibold : .regular))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(category == item ? Color.accentColor : Color.primary)
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        category == item ? Color.accentColor.opacity(0.13) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-tab-\(item.rawValue)")
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 26)
        .padding(.horizontal, 12)
        .padding(.bottom, 18)
        .frame(width: 168, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Общие элементы настроек

    private enum SettingsStatus {
        case ok
        case idle
        case warn
        case busy
    }

    private func statusDot(_ status: SettingsStatus?) -> AnyView? {
        guard let status else { return nil }
        if status == .busy {
            return AnyView(ProgressView().controlSize(.small))
        }
        let color: Color
        switch status {
        case .ok: color = Color(nsColor: .systemGreen)
        case .warn: color = Color(nsColor: .systemOrange)
        case .idle: color = Color(nsColor: .tertiaryLabelColor)
        case .busy: color = .clear
        }
        return AnyView(
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        )
    }

    private func settingsGroupLabel(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }

    private func settingsPanel<Content: View>(
        _ label: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if let label {
                settingsGroupLabel(label)
            }
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
            )
        }
    }

    private func settingsRowDivider(leading: CGFloat = 54) -> some View {
        Divider().padding(.leading, leading)
    }

    private func settingsRow<Trailing: View>(
        icon: String?,
        title: String,
        subtitle: String? = nil,
        status: SettingsStatus? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .frame(width: 28, height: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if let subtitle {
                    HStack(spacing: 6) {
                        if let dot = statusDot(status) { dot }
                        Text(verbatim: subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing()
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 54)
    }

    private func settingsRow(
        icon: String?,
        title: String,
        subtitle: String? = nil,
        status: SettingsStatus? = nil
    ) -> some View {
        settingsRow(icon: icon, title: title, subtitle: subtitle, status: status) {
            EmptyView()
        }
    }

    // MARK: - Категория «Основное»

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsPanel("Язык") {
                HStack(spacing: 12) {
                    Text("Язык интерфейса")
                    Spacer(minLength: 8)
                    Picker("Язык интерфейса", selection: $appLanguage) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 140)
                    .accessibilityIdentifier("app-language")
                    .onChange(of: appLanguage) { newValue in
                        newValue.apply()
                        showsLanguageRestart = true
                    }
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
            }
            settingsPanel("Сегодня") {
                Toggle("Управленческие решения", isOn: $model.showManage)
                    .toggleStyle(.checkbox)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                Divider().padding(.horizontal, 14)
                Toggle("Проектные: вернувшиеся и квадрант 1", isOn: $model.showProject)
                    .toggleStyle(.checkbox)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
            }
        }
    }

    // MARK: - Категория «Разделы»

    private var sectionsTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsPanel("Показывать разделы") {
                let sections = AvedoCore.Section.allCases.filter(\.canHide)
                ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                    HStack(spacing: 12) {
                        Image(systemName: sectionIcon(section))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        Text(verbatim: section.title)
                            .font(.system(size: 13, weight: .medium))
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
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    if index < sections.count - 1 {
                        Divider().padding(.leading, 50)
                    }
                }
            }
            settingsPanel("Задачи") {
                Toggle("Показывать колонку «Закрыты» на доске", isOn: $model.showClosed)
                    .toggleStyle(.checkbox)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 38)
                    .accessibilityIdentifier("settings-show-closed")
            }
        }
    }

    // MARK: - Категория «Интеграции»

    private var integrationsTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsPanel("Системные приложения") {
                calendarSettingsBlock
                settingsRowDivider()
                mailSettingsBlock
                settingsRowDivider()
                mailIndexRow
                settingsRowDivider()
                remindersSettingsBlock
                settingsRowDivider()
                notesSettingsBlock
            }
            settingsPanel("Поиск и агенты") {
                spotlightSettingsBlock
                settingsRowDivider()
                mcpSettingsBlock
            }
        }
    }

    // MARK: - MCP

    /// Локальный MCP-сервер: тумблер, статус и два готовых JSON для клиента.
    /// Пользователь сам выбирает современный (macOS 15+) или совместимый
    /// (macOS 13+) helper; на 13–14 современный показан недоступным.
    @ViewBuilder
    private var mcpSettingsBlock: some View {
        settingsRow(
            icon: "puzzlepiece.extension",
            title: deskLocalized("MCP-сервер"),
            subtitle: model.mcpStatus.title,
            status: model.mcpEnabled ? .ok : .idle
        ) {
            Toggle("MCP-сервер", isOn: $model.mcpEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("mcp-enabled")
        }
        Divider().padding(.leading, 54)
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Разрешить изменение задач")
                    .font(.system(size: 13, weight: .medium))
                Text(
                    LocalizedStringKey(
                        model.mcpEnabled && model.mcpAllowTaskWrites
                            ? "Изменение задач разрешено"
                            : "Только чтение"
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mcp-task-writes-status")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("Разрешить изменение задач", isOn: $model.mcpAllowTaskWrites)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!model.mcpEnabled)
                .accessibilityIdentifier("mcp-allow-task-writes")
        }
        .padding(.leading, 54)
        .padding(.trailing, 14)
        .frame(minHeight: 52)
        ForEach(MCPConfiguration.Helper.allCases, id: \.self) { helper in
            mcpHelperRow(helper)
        }
    }

    @ViewBuilder
    private func mcpHelperRow(_ helper: MCPConfiguration.Helper) -> some View {
        let available = helper.isAvailable(
            onMacOSMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        )
        VStack(spacing: 0) {
            Divider().padding(.leading, 54)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(helper.titleKey))
                        .font(.system(size: 12, weight: .medium))
                    if !available, let unavailableKey = helper.unavailableKey {
                        Text(LocalizedStringKey(unavailableKey))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier(helper.availabilityAccessibilityIdentifier)
                    }
                }
                Spacer(minLength: 8)
                Button("Скопировать конфигурацию") {
                    let json = MCPConfiguration.clientJSON(
                        bundleURL: Bundle.main.bundleURL,
                        variant: helper
                    )
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(json, forType: .string)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!available)
                .accessibilityIdentifier(helper.copyAccessibilityIdentifier)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(helper.accessibilityIdentifier)
    }

    // MARK: - Категория «Данные»

    /// Резервная копия Store и восстановление из архива.
    private var dataTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsPanel("Резервная копия") {
                settingsRow(
                    icon: "internaldrive",
                    title: deskLocalized("Копия Store"),
                    subtitle: deskLocalized("Задачи, проекты, люди, компании, аналитика и настройки")
                ) {
                    HStack(spacing: 8) {
                        Button("Экспортировать…") {
                            exportStore()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("store-export")
                        Button("Восстановить…") {
                            restoreStore()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .accessibilityIdentifier("store-restore")
                        if storeDataBusy {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .disabled(storeDataBusy || model.storeDirectory == nil)
                }
                if let text = storeDataStatus.text {
                    Text(verbatim: text)
                        .font(.system(size: 12))
                        .foregroundStyle(storeDataStatus.isError ? Color(nsColor: .systemRed) : .secondary)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                        .accessibilityIdentifier("store-status")
                }
                if storeDataNeedsRestart {
                    Button("Перезапустить Avedo") {
                        AppLanguage.relaunch()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                    .accessibilityIdentifier("store-restart")
                }
                settingsRowDivider()
                HStack(spacing: 12) {
                    Text("Папка данных")
                        .font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 8)
                    Button("Показать в Finder") {
                        openURL(FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
                            .appendingPathComponent("Avedo", isDirectory: true).absoluteString ?? "")
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("settings-data-folder")
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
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
    @ViewBuilder
    private var spotlightSettingsBlock: some View {
        let status = model.spotlightIndexStatus
        settingsRow(
            icon: "magnifyingglass",
            title: deskLocalized("Spotlight"),
            subtitle: spotlightSubtitle(status),
            status: spotlightDot(status)
        ) {
            Toggle("Показывать элементы Avedo", isOn: $model.spotlightEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("spotlight-enabled")
        }
    }

    private func spotlightSubtitle(_ status: SpotlightIndexStatus) -> String {
        let base = deskLocalized("Задачи, заметки и письма.")
        if let title = status.title {
            return "\(title) · \(base)"
        }
        return base
    }

    private func spotlightDot(_ status: SpotlightIndexStatus) -> SettingsStatus {
        if status.isBusy { return .busy }
        if let title = status.title, title == deskLocalized("Не удалось обновить индекс Spotlight.") {
            return .warn
        }
        if status.title != nil { return .ok }
        return model.spotlightEnabled ? .idle : .idle
    }

    // MARK: - Календарь в настройках

    /// Состояние календаря: подключение, причина, сводка и повторная проверка.
    @ViewBuilder
    private var calendarSettingsBlock: some View {
        let status = model.calendarStatus
        settingsRow(
            icon: "calendar",
            title: deskLocalized("Календарь"),
            subtitle: calendarSubtitle(status),
            status: status.checking ? .busy : (status.connected ? .ok : (status.issue != nil ? .warn : .idle))
        ) {
            HStack(spacing: 8) {
                Button("Проверить") {
                    model.recheckCalendar()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(status.checking)
                .accessibilityIdentifier("settings-calendar-recheck")
                if !status.connected {
                    Button("Подключить") {
                        model.connectCalendar()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(status.checking)
                    .accessibilityIdentifier("settings-calendar-connect")
                }
                Menu {
                    if status.issue?.needsAccessSettings ?? false {
                        Button("Открыть настройки доступа") {
                            openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")
                        }
                        .accessibilityIdentifier("settings-calendar-access")
                    }
                    Button("Открыть Интернет-аккаунты…") {
                        openURL("x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension")
                    }
                    .accessibilityIdentifier("settings-calendar-accounts")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Ещё")
                .accessibilityIdentifier("settings-calendar-menu")
            }
        }
        if let issue = status.issue {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: issue.title)
                    .font(.system(size: 12, weight: .medium))
                Text(verbatim: issue.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings-calendar-issue")
            }
            .padding(.leading, 54)
            .padding(.trailing, 14)
            .padding(.bottom, 10)
        }
    }

    private func calendarSubtitle(_ status: CalendarStatus) -> String {
        if status.checking { return deskLocalized("Проверяю…") }
        if status.connected {
            return String(
                format: deskLocalized("Подключено · календари: %d · события: %d"),
                status.calendars,
                status.events
            )
        }
        if let issue = status.issue { return issue.title }
        return deskLocalized("Не проверено")
    }

    // MARK: - Почта в настройках

    /// Состояние почты: подключение, сводка, повторная проверка и автоматическая индексация.
    @ViewBuilder
    private var mailSettingsBlock: some View {
        let status = model.mailStatus
        settingsRow(
            icon: "envelope",
            title: deskLocalized("Почта"),
            subtitle: mailSubtitle(status),
            status: status.checking ? .busy : (status.connected ? .ok : (status.issue != nil ? .warn : .idle))
        ) {
            HStack(spacing: 8) {
                Button("Проверить") {
                    model.recheckMail()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(status.checking)
                .accessibilityIdentifier("settings-mail-recheck")
                Menu {
                    Button("Открыть Почту") {
                        MailApp.open()
                    }
                    Button("Настройки автоматизации") {
                        MailApp.openAutomationSettings()
                    }
                    Button("Открыть Интернет-аккаунты…") {
                        MailApp.openInternetAccounts()
                    }
                    .accessibilityIdentifier("settings-mail-accounts")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel("Ещё")
                .accessibilityIdentifier("settings-mail-menu")
            }
        }
        if let issue = status.issue {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: issue.title)
                    .font(.system(size: 12, weight: .medium))
                Text(verbatim: issue.message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings-mail-issue")
            }
            .padding(.leading, 54)
            .padding(.trailing, 14)
            .padding(.bottom, 10)
        }
    }

    private var mailIndexRow: some View {
        HStack(alignment: .center, spacing: 12) {
            Text("Индексировать письма локально")
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Toggle("Индексировать письма локально", isOn: $model.mailAutoIndexEnabled)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("settings-mail-index")
                .help("В фоне читать тела писем текущего ящика для поиска по тексту")
        }
        .padding(.leading, 54)
        .padding(.trailing, 14)
        .frame(minHeight: 40)
    }

    private func mailSubtitle(_ status: MailStatus) -> String {
        if status.checking { return deskLocalized("Проверяю…") }
        if status.connected {
            return String(
                format: deskLocalized("Подключена · аккаунты: %d · непрочитанных: %d"),
                status.accounts,
                status.unread
            )
        }
        if let issue = status.issue { return issue.title }
        return deskLocalized("Не проверено")
    }

    // MARK: - Напоминания в настройках

    /// Список «Avedo»: где он лежит и как задачи с телефона попадают в «Разобрать».
    @ViewBuilder
    private var remindersSettingsBlock: some View {
        settingsRow(
            icon: "checklist",
            title: deskLocalized("Напоминания"),
            subtitle: deskLocalized("Список «Avedo»"),
            status: .ok
        )
        if model.remindersListIsLocal {
            Text("Список локальный: на телефон он не попадёт.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.leading, 54)
                .padding(.trailing, 14)
                .padding(.bottom, 10)
                .accessibilityIdentifier("settings-reminders-local")
        }
    }

    // MARK: - Заметки в настройках

    @ViewBuilder
    private var notesSettingsBlock: some View {
        settingsRow(
            icon: "note.text",
            title: deskLocalized("Заметки"),
            subtitle: notesSubtitle,
            status: .ok
        )
    }

    private var notesSubtitle: String {
        if case .connected(let picture) = model.notesLink {
            return String(format: deskLocalized("%d заметок · все папки"), picture.notes.count)
        }
        return deskLocalized("Все папки")
    }

    // MARK: - Категория «Поиск и ИИ»

    private var searchTab: some View {
        VStack(alignment: .leading, spacing: 20) {
            settingsPanel("Модель эмбеддингов") {
                Group {
                    if embeddingFormIsOpen {
                        embeddingEditor
                    } else {
                        embeddingSummary
                    }
                }
                .padding(14)
            }
            settingsPanel("Команды агента") {
                if model.commands.isEmpty {
                    Text("Команд нет")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 42)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Picker("Строка", selection: $model.editingCommandID) {
                            ForEach(model.commands) { command in
                                Text(command.title).tag(Optional(command.id))
                            }
                        }
                        .pickerStyle(.radioGroup)
                        .accessibilityIdentifier("agent-command")
                        Text("Флаги запуска выбранной команды")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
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
                    .padding(14)
                }
            }
        }
    }

    // MARK: - Категория «Уведомления»

    @ViewBuilder
    private var notificationsTab: some View {
        settingsPanel("Уведомления") {
            settingsRow(
                icon: "bell",
                title: NotificationPermission.statusTitle(notificationStatus),
                subtitle: notificationSubtitle,
                status: notificationStatus == .authorized ? .ok : .idle
            ) {
                HStack(spacing: 8) {
                    if notificationStatus == .notDetermined {
                        Button("Запросить доступ") {
                            Task {
                                await NotificationPermission.requestIfNeeded()
                                notificationStatus = await NotificationPermission.currentStatus()
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .accessibilityIdentifier("settings-notification-request")
                    }
                    Button("Открыть настройки…") {
                        NotificationPermission.openSystemSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("settings-notification-settings")
                }
            }
        }
        .task {
            notificationStatus = await NotificationPermission.currentStatus()
        }
    }

    private var notificationSubtitle: String {
        if notificationStatus == .authorized {
            return deskLocalized("Новые письма")
        }
        return deskLocalized("Системные уведомления")
    }

    // MARK: - Категория «О приложении»

    private var aboutTab: some View {
        settingsPanel {
            HStack(spacing: 13) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Avedo")
                        .font(.system(size: 15, weight: .bold))
                    Text(verbatim: versionText)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            if updates.isEnabled {
                Divider()
                updatesSection
            }
            Divider()
            HStack(spacing: 12) {
                Text("Знакомство")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
                Button("Показать") {
                    NotificationCenter.default.post(name: .avedoShowIntro, object: nil)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("settings-intro-show")
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 42)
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

    private var versionText: String {
        let version = updates.version.isEmpty ? "—" : updates.version
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let value = build.isEmpty ? version : "\(version) (\(build))"
        return String(format: deskLocalized("Версия %@"), value)
    }

    /// Блок «Обновления»: состояние, ручная проверка и автообновление.
    @ViewBuilder
    private var updatesSection: some View {
        HStack(spacing: 12) {
            Text("Автообновление")
                .font(.system(size: 13, weight: .medium))
            Spacer(minLength: 8)
            Toggle("Автообновление", isOn: $updates.automaticUpdates)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityIdentifier("settings-update-automatic")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 42)
        Divider()
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: updates.statusText)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("settings-update-status")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) {
                Button("Проверить обновления…") {
                    updates.checkForUpdates()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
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
                    .controlSize(.small)
                    .accessibilityIdentifier("settings-update-install")
                case .download:
                    Button("Обновить приложение") {
                        updates.performPrimaryAction()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .accessibilityIdentifier("settings-update-download")
                case .none:
                    EmptyView()
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 42)
    }

    private func sectionIcon(_ section: AvedoCore.Section) -> String {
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
