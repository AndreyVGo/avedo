import AppKit
import AvedoCore
import SwiftUI

struct CalendarView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var pendingDelete: AvedoEvent?

    private static let timeColumnWidth: CGFloat = 86
    private static let palette: [NSColor] = [
        .systemGreen,
        .systemBlue,
        .systemPurple,
        .systemOrange,
        .systemTeal,
        .systemPink,
        .systemIndigo,
        .systemRed,
    ]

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
            AvedoPlaceholder(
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
        VStack(alignment: .leading, spacing: 0) {
            toolbar
                .padding(.horizontal, AvedoSpacing.page)
                .padding(.top, 4)
                .padding(.bottom, 12)
            if let issue = model.calendarIssue, issue.isConnectionFailure {
                staleBanner(issue)
                    .padding(.horizontal, AvedoSpacing.page)
                    .padding(.bottom, 6)
            }
            weekStrip
                .padding(.horizontal, AvedoSpacing.page)
                .padding(.bottom, 14)
            Divider()
            ScrollView {
                agenda(day)
                    .padding(.horizontal, AvedoSpacing.page)
                    .padding(.top, 14)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Тулбар

    private var toolbar: some View {
        HStack(spacing: 10) {
            navGroup
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: AvedoDateText.calendarDayTitle(model.calendarDay))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                Text(verbatim: AvedoDateText.calendarWeekday(model.calendarDay))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.leading, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("calendar-day")
            Spacer(minLength: 8)
            Button {
                model.loadCalendar()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 18, height: 16)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(model.calendarChecking)
            .help("Обновить")
            .accessibilityLabel("Обновить")
            .accessibilityIdentifier("calendar-refresh")
            Button {
                model.createCalendarEvent()
            } label: {
                Label("Новое событие", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityIdentifier("calendar-new")
        }
    }

    private var navGroup: some View {
        HStack(spacing: 1) {
            Button {
                shiftDay(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Предыдущий день")
            .accessibilityLabel("Предыдущий день")
            .accessibilityIdentifier("calendar-previous")
            Button("Сегодня") {
                model.showCalendar(day: Date())
            }
            .buttonStyle(.plain)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .frame(height: 22)
            .help("Сегодня")
            .accessibilityIdentifier("calendar-today")
            Button {
                shiftDay(1)
            } label: {
                Image(systemName: "chevron.right")
                    .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Следующий день")
            .accessibilityLabel("Следующий день")
            .accessibilityIdentifier("calendar-next")
        }
        .padding(2)
        .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        )
    }

    private func shiftDay(_ delta: Int) {
        let calendar = Calendar.current
        let next = calendar.date(byAdding: .day, value: delta, to: model.calendarDay) ?? model.calendarDay
        model.showCalendar(day: next)
    }

    // MARK: - Недельная полоса

    private var weekStrip: some View {
        HStack(spacing: 6) {
            ForEach(weekDays, id: \.self) { day in
                weekDayCell(day)
            }
        }
    }

    private var weekDays: [Date] {
        CalendarWeek.days(containing: model.calendarDay)
    }

    private func weekDayCell(_ day: Date) -> some View {
        let calendar = Calendar.current
        let selected = calendar.isDate(day, inSameDayAs: model.calendarDay)
        let today = calendar.isDateInToday(day)
        let weekend = CalendarWeek.isWeekend(day, calendar: calendar)
        let dayEvents = events(for: day)
        let weekdayColor: Color = selected
            ? .accentColor
            : (weekend ? Color(nsColor: .secondaryLabelColor) : Color(nsColor: .tertiaryLabelColor))
        let numberColor: Color = selected
            ? .accentColor
            : (today ? .accentColor : (weekend ? Color(nsColor: .secondaryLabelColor) : Color(nsColor: .labelColor)))
        return Button {
            model.showCalendar(day: day)
        } label: {
            VStack(spacing: 3) {
                Text(verbatim: AvedoDateText.calendarShortWeekday(day))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(weekdayColor)
                Text(verbatim: "\(calendar.component(.day, from: day))")
                    .font(.system(size: 17, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(numberColor)
                HStack(spacing: 3) {
                    ForEach(Array(dayEvents.prefix(3).enumerated()), id: \.offset) { _, event in
                        Circle()
                            .fill(color(for: event))
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .padding(.horizontal, 4)
            .frame(minHeight: 60, alignment: .top)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.accentColor.opacity(0.14))
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(AvedoDateText.calendarWeekday(day)), \(calendar.component(.day, from: day))"))
        .accessibilityIdentifier("calendar-week-\(Int(day.timeIntervalSince1970))")
    }

    private func events(for day: Date) -> [AvedoEvent] {
        let calendar = Calendar.current
        let key = calendar.startOfDay(for: day)
        if let picture = model.calendarDays[key] {
            return picture.events.sorted { $0.starts < $1.starts }
        }
        if case .connected(let picture) = model.calendarLink,
           calendar.isDate(picture.day, inSameDayAs: day) {
            return picture.events.sorted { $0.starts < $1.starts }
        }
        return []
    }

    // MARK: - Агенда

    private func agenda(_ day: CalendarDay) -> some View {
        let allDay = day.events.filter(\.allDay).sorted { $0.starts < $1.starts }
        let timed = day.events.filter { !$0.allDay }.sorted { $0.starts < $1.starts }
        return Group {
            if day.events.isEmpty {
                emptyDay
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if !allDay.isEmpty {
                        allDayRow(allDay)
                    }
                    if !timed.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(timed) { event in
                                timedRow(event)
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyDay: some View {
        VStack(spacing: 8) {
            Image(systemName: "calendar")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
                .opacity(0.55)
                .accessibilityHidden(true)
            Text("На этот день событий нет")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 54)
        .accessibilityIdentifier("calendar-empty")
    }

    private func allDayRow(_ events: [AvedoEvent]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("Весь день")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .frame(width: Self.timeColumnWidth, alignment: .trailing)
                .padding(.top, 5)
            CalendarFlowLayout(spacing: 6) {
                ForEach(events) { event in
                    allDayChip(event)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func allDayChip(_ event: AvedoEvent) -> some View {
        Button {
            model.editCalendarEvent(event.id)
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(color(for: event))
                    .frame(width: 5, height: 14)
                Text(verbatim: eventTitle(event))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(.plain)
        .contextMenu {
            eventMenuItems(event)
        }
        .accessibilityIdentifier("calendar-event-\(event.id)")
    }

    private func timedRow(_ event: AvedoEvent) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .trailing, spacing: 1) {
                Text(verbatim: event.starts.formatted(AvedoDateText.time))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(verbatim: event.ends.formatted(AvedoDateText.time))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
            .frame(width: Self.timeColumnWidth, alignment: .trailing)
            .padding(.top, 10)
            eventCard(event)
        }
    }

    private func eventCard(_ event: AvedoEvent) -> some View {
        let tint = color(for: event)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                model.editCalendarEvent(event.id)
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: eventTitle(event))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                        Text(verbatim: calendarTitle(event))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: eventTitle(event)))
            .accessibilityIdentifier("calendar-event-\(event.id)")
            EllipsisMenu(label: deskLocalized("Действия"), identifier: "calendar-menu-\(event.id)") {
                eventMenuItems(event)
            }
        }
        .padding(.vertical, 9)
        .padding(.leading, 23)
        .padding(.trailing, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(tint)
                .frame(width: 3)
                .padding(.vertical, 9)
                .padding(.leading, 10)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
        .contextMenu {
            eventMenuItems(event)
        }
    }

    @ViewBuilder
    private func eventMenuItems(_ event: AvedoEvent) -> some View {
        Button {
            model.editCalendarEvent(event.id)
        } label: {
            Label("Изменить", systemImage: "pencil")
        }
        Button(role: .destructive) {
            pendingDelete = event
        } label: {
            Label("Удалить", systemImage: "trash")
        }
        .accessibilityIdentifier("calendar-delete-\(event.id)")
    }

    private func eventTitle(_ event: AvedoEvent) -> String {
        let trimmed = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? deskLocalized("Без названия") : event.title
    }

    private func calendarTitle(_ event: AvedoEvent) -> String {
        let trimmed = event.calendarTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? deskLocalized("Календарь") : event.calendarTitle
    }

    private func color(for event: AvedoEvent) -> Color {
        let key = event.calendarID.isEmpty ? event.calendarTitle : event.calendarID
        var hash: UInt64 = 5381
        for scalar in key.unicodeScalars {
            hash = (hash &* 33) &+ UInt64(scalar.value)
        }
        let index = Int(hash % UInt64(Self.palette.count))
        return Color(nsColor: Self.palette[index])
    }

    // MARK: - Состояния и действия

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
        .accessibilityIdentifier("calendar-issue")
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
}

/// Переносит чипы «Весь день» на следующую строку, когда не хватает ширины.
private struct CalendarFlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            widest = max(widest, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(
            width: proposal.width ?? widest,
            height: y + rowHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
