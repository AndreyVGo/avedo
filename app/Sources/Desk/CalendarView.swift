import DeskCore
import SwiftUI

struct CalendarView: View {
    @ObservedObject var model: DeskModel
    @State private var pendingDelete: DeskEvent?

    var body: some View {
        switch model.calendarLink {
        case .notConnected:
            VStack(spacing: 12) {
                ContentUnavailableView {
                    Text("Календарь не подключён")
                }
                .accessibilityIdentifier("calendar-disconnected")
                refreshButton
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .connected(let day):
            connected(day)
        }
    }

    private var refreshButton: some View {
        Button("Обновить") {
            model.loadCalendar()
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("calendar-refresh")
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
