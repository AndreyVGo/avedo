import Foundation
import Testing
@testable import AvedoCore

@MainActor
private final class PlanCalendar: CalendarStoring {
    var access = true
    var events: [AvedoEvent] = []
    private(set) var reads = 0

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        _ = requestsAccess
        _ = force
        guard access else {
            update(.failure(.denied))
            return
        }
        reads += 1
        let calendar = Calendar.current
        var result: [Date: CalendarDay] = [:]
        for day in Set(days.map { calendar.startOfDay(for: $0) }) {
            let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            let visible = events.filter { $0.starts < end && $0.ends > day }
            result[day] = CalendarDay(day: day, calendars: [AvedoCalendar(id: "home", title: "Дом")], events: visible)
        }
        update(.days(result))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? { nil }
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? { nil }
    func remove(eventID: String, on day: Date) -> Bool { false }
}

@MainActor
struct DayPlanTests {
    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 9) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }

    private func event(_ title: String, on day: Date) -> AvedoEvent {
        AvedoEvent(
            id: AvedoEvent.rowID(identifier: "e-\(title)", starts: day),
            calendarID: "home",
            calendarTitle: "Дом",
            title: title,
            starts: day,
            ends: day.addingTimeInterval(3600),
            allDay: false
        )
    }

    private func snapshot() -> AvedoSnapshot {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Вернувшаяся", column: .back, quadrant: 1),
            WorkCard(id: "T-2", title: "Срочная", column: .new, quadrant: 1),
            WorkCard(id: "T-3", title: "Обычная", column: .new, quadrant: 3),
            WorkCard(id: "T-4", title: "Закрыта", column: .done, quadrant: 1),
        ]
        return snapshot
    }

    @Test func todayPlanShowsTasksAndMeetings() {
        let model = AvedoModel(snapshot: snapshot(), store: nil)
        let gate = PlanCalendar()
        let now = date(2026, 12, 21, 9)
        gate.events = [event("Планёрка", on: date(2026, 12, 21, 10))]
        model.use(gate)
        model.loadDayPlan(now: now)

        let plan = model.dayPlan(now: now)
        #expect(plan.isToday)
        #expect(plan.tasks.map(\.id) == ["T-1", "T-2"])
        #expect(plan.meetings.map(\.title) == ["Планёрка"])
        #expect(plan.entries.count == 3)
        #expect(plan.meetings.first?.detail.contains("–") == true)
    }

    @Test func emptyTodayFallsBackToNearestUpcomingDay() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let gate = PlanCalendar()
        let now = date(2026, 12, 21, 9)
        gate.events = [event("Созвон", on: date(2026, 12, 23, 11))]
        model.use(gate)
        model.loadDayPlan(now: now)

        let plan = model.dayPlan(now: now)
        #expect(!plan.isToday)
        #expect(Calendar.current.isDate(plan.day, inSameDayAs: date(2026, 12, 23, 11)))
        #expect(plan.tasks.isEmpty)
        #expect(plan.meetings.map(\.title) == ["Созвон"])
    }

    @Test func noCalendarAndNoTasksGivesEmptyPlan() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let now = date(2026, 12, 21, 9)
        model.loadDayPlan(now: now)
        let plan = model.dayPlan(now: now)
        #expect(plan.isEmpty)
    }

    @Test func tasksOnlyPlanHasNoMeetingsWhenCalendarDenied() {
        let model = AvedoModel(snapshot: snapshot(), store: nil)
        let gate = PlanCalendar()
        gate.access = false
        let now = date(2026, 12, 21, 9)
        model.use(gate)
        model.loadDayPlan(now: now)

        let plan = model.dayPlan(now: now)
        #expect(plan.isToday)
        #expect(plan.tasks.map(\.id) == ["T-1", "T-2"])
        #expect(plan.meetings.isEmpty)
    }

    @Test func todayTasksWinOverUpcomingMeetings() {
        let model = AvedoModel(snapshot: snapshot(), store: nil)
        let gate = PlanCalendar()
        let now = date(2026, 12, 21, 9)
        gate.events = [event("Созвон", on: date(2026, 12, 23, 11))]
        model.use(gate)
        model.loadDayPlan(now: now)

        let plan = model.dayPlan(now: now)
        #expect(plan.isToday)
        #expect(plan.tasks.count == 2)
        #expect(plan.meetings.isEmpty)
    }
}
