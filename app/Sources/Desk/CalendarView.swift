import AppKit
import DeskCore
import SwiftUI

struct CalendarView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var pendingDelete: DeskEvent?

    var body: some View {
        Group {
            if model.calendarChecking, !isConnected {
                checking
            } else {
                switch model.calendarLink {
                case .notConnected:
                    disconnected
                case .connected(let day):
                    connected(day)
                }
            }
        }
    }

    private var isConnected: Bool {
        if case .connected = model.calendarLink { return true }
        return false
    }

    /// Проверка доступа и чтение: старый «Календарь не подключён» не мелькает.
    private var checking: some View {
        VStack(spacing: 12) {
            ProgressView("Проверяю календарь…")
                .controlSize(.small)
                .accessibilityIdentifier("calendar-checking")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Экран без подключения: заголовок, причина и кнопки зависят от `calendarIssue`.
    private var disconnected: some View {
        let issue = model.calendarIssue
        return VStack(spacing: 12) {
            DeskPlaceholder(
                title: issue?.title ?? "Календарь не подключён",
                systemImage: symbol(for: issue),
                message: issue?.message ?? CalendarIssue.notDetermined.message
            )
            .accessibilityIdentifier(issue == .noCalendars ? "calendar-no-calendars" : "calendar-disconnected")
            HStack(spacing: 8) {
                if issue == .noCalendars {
                    Button("Проверить снова") {
                        model.recheckCalendar()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.calendarChecking)
                    .accessibilityIdentifier("calendar-refresh")
                    internetAccountsButton
                } else {
                    Button("Подключить календарь") {
                        model.connectCalendar()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.calendarChecking)
                    .accessibilityIdentifier("calendar-connect")
                    if issue != .notDetermined {
                        recheckButton
                    }
                    if issue?.needsAccessSettings ?? false {
                        accessSettingsButton
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var recheckButton: some View {
        Button("Проверить снова") {
            model.recheckCalendar()
        }
        .buttonStyle(.bordered)
        .disabled(model.calendarChecking)
        .accessibilityIdentifier("calendar-refresh")
    }

    private var accessSettingsButton: some View {
        Button("Открыть настройки доступа") {
            openAccessSettings()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("calendar-open-access-settings")
    }

    private var internetAccountsButton: some View {
        Button("Интернет-аккаунты…") {
            openInternetAccounts()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("calendar-open-accounts")
        .help("Добавить Google, Яндекс или другой календарный аккаунт в macOS")
    }

    private func connected(_ day: CalendarDay) -> some View {
        let events = Dictionary(grouping: day.events, by: \.calendarID)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                DatePicker(
                    "День",
                    selection: Binding(
                        get: { model.calendarDay },
                        set: { model.showCalendar(day: $0) }
                    ),
                    displayedComponents: .date
                )
                .labelsHidden()
                .accessibilityIdentifier("calendar-day")
                refreshButton
                Button("Новое событие") {
                    model.createCalendarEvent()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("calendar-new")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            if let issue = model.calendarIssue, issue.isConnectionFailure {
                staleBanner(issue)
            }
            if day.events.isEmpty {
                Text("На этот день событий нет")
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("calendar-empty")
            }
            List {
                ForEach(day.calendars) { calendar in
                    Section(calendar.title) {
                        ForEach(events[calendar.id] ?? []) { event in
                            eventRow(event)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .confirmationDialog(
            "Удалить событие?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let pendingDelete {
                    model.removeCalendarEvent(pendingDelete.id)
                }
                pendingDelete = nil
            }
        }
    }

    /// День уже показан, но обновить его не удалось: причина и время последней загрузки.
    private func staleBanner(_ issue: CalendarIssue) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(issue.title)
                    .font(.callout.weight(.medium))
                Text(issue.message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let loaded = model.calendarLastLoaded {
                    Text("Показаны данные на \(loaded.formatted(date: .omitted, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Повторить") {
                model.recheckCalendar()
            }
            .buttonStyle(.bordered)
            .disabled(model.calendarChecking)
            if issue.needsAccessSettings {
                accessSettingsButton
            }
        }
        .padding(.horizontal, 16)
        .accessibilityIdentifier("calendar-issue")
    }

    private var refreshButton: some View {
        Button("Обновить") {
            model.loadCalendar()
        }
        .buttonStyle(.bordered)
        .disabled(model.calendarChecking)
        .accessibilityIdentifier("calendar-refresh")
    }

    private func symbol(for issue: CalendarIssue?) -> String {
        switch issue {
        case .denied?:
            return "lock.shield"
        case .notDetermined?:
            return "calendar.badge.exclamationmark"
        case .noCalendars?:
            return "calendar.badge.plus"
        case .failed?:
            return "exclamationmark.triangle"
        case nil:
            return "calendar"
        }
    }

    private func openAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    private func openInternetAccounts() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Internet-Accounts-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private func eventRow(_ event: DeskEvent) -> some View {
        let whenText = when(event)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                model.editCalendarEvent(event.id)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title.isEmpty ? whenText : event.title)
                        .foregroundStyle(Color(nsColor: .labelColor))
                    Text(whenText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("calendar-event-\(event.id)")
            Spacer(minLength: 8)
            Button("Удалить") {
                pendingDelete = event
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("calendar-delete-\(event.id)")
        }
    }

    private func when(_ event: DeskEvent) -> String {
        DeskDateText.calendarWhen(event)
    }
}
