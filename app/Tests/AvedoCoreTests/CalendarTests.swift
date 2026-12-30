import Foundation
import Testing
@testable import AvedoCore

@MainActor
private final class FakeCalendar: CalendarStoring {
    enum Access {
        case full
        case denied
        case notDetermined
        case failed(String)

        var isFull: Bool {
            if case .full = self { return true }
            return false
        }
    }

    var access: Access = .denied
    var calendars: [AvedoCalendar] = []
    var events: [AvedoEvent] = []
    private(set) var reads = 0
    private(set) var writes = 0
    private(set) var screens: [CalendarScreenRequest] = []
    private(set) var requests: [(days: [Date], access: Bool, force: Bool)] = []

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        let calendar = Calendar.current
        let normalized = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        requests.append((normalized, requestsAccess, force))
        switch access {
        case .denied:
            update(.failure(.denied))
            return
        case .notDetermined:
            update(.failure(.notDetermined))
            return
        case .failed(let text):
            update(.failure(.failed(text)))
            return
        case .full:
            break
        }
        reads += 1
        var result: [Date: CalendarDay] = [:]
        for day in normalized {
            let bounds = Self.bounds(day)
            let visible = events.filter { $0.starts < bounds.end && $0.ends > bounds.start }
            result[day] = CalendarDay(day: bounds.start, calendars: calendars, events: visible)
        }
        update(.days(result))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? {
        guard access.isFull, let calendar = calendars.first else { return nil }
        let start = Calendar.current.date(
            bySettingHour: 9,
            minute: 0,
            second: 0,
            of: Calendar.current.startOfDay(for: day)
        ) ?? day
        let identifier = "new-\(events.count + 1)"
        let event = AvedoEvent(
            id: AvedoEvent.rowID(identifier: identifier, starts: start),
            calendarID: calendar.id,
            calendarTitle: calendar.title,
            title: "",
            starts: start,
            ends: start.addingTimeInterval(3600),
            allDay: false
        )
        events.append(event)
        writes += 1
        guard let url = CalendarSystemScreen.url(identifier: identifier, starts: start) else { return nil }
        let request = CalendarScreenRequest(eventID: event.id, url: url)
        screens.append(request)
        return request
    }

    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? {
        guard access.isFull, let event = events.first(where: { $0.id == eventID }) else { return nil }
        let identifier = event.id.split(separator: "\t", maxSplits: 1).first.map(String.init) ?? event.id
        guard let url = CalendarSystemScreen.url(identifier: identifier, starts: event.starts) else { return nil }
        let request = CalendarScreenRequest(eventID: event.id, url: url)
        screens.append(request)
        return request
    }

    func remove(eventID: String, on day: Date) -> Bool {
        guard access.isFull, let index = events.firstIndex(where: { $0.id == eventID }) else { return false }
        events.remove(at: index)
        writes += 1
        return true
    }

    private static func bounds(_ day: Date) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }
}

@MainActor
struct CalendarTests {
    private func day() -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 5)) ?? Date()
    }

    private func model() -> AvedoModel {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "C-1", title: "Карточка", column: .back, quadrant: 1),
        ]
        return AvedoModel(snapshot: snapshot, store: nil)
    }

    private func event(title: String, hour: Int, identifier: String = "item-1") -> AvedoEvent {
        event(title: title, hour: hour, on: day(), identifier: identifier)
    }

    private func event(title: String, hour: Int, on base: Date, identifier: String = "item-1") -> AvedoEvent {
        let start = Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: base) ?? base
        return AvedoEvent(
            id: AvedoEvent.rowID(identifier: identifier, starts: start),
            calendarID: "home",
            calendarTitle: "Дом",
            title: title,
            starts: start,
            ends: start.addingTimeInterval(3600),
            allDay: false
        )
    }

    @Test func calendarWhenKeepsAllDayAndTimeRangeText() {
        var item = event(title: "План", hour: 10)
        let expected = "\(item.starts.formatted(date: .omitted, time: .shortened))–\(item.ends.formatted(date: .omitted, time: .shortened))"
        #expect(AvedoDateText.calendarWhen(item) == expected)
        #expect(AvedoDateText.dayPlanWhen(item) == expected)
        item.allDay = true
        #expect(AvedoDateText.calendarWhen(item) == "Весь день")
        #expect(AvedoDateText.dayPlanWhen(item) == "весь день")
    }

    @Test func systemScreenURLUsesIdentifierAndUTCStart() {
        let start = Date(timeIntervalSince1970: 0)
        let url = CalendarSystemScreen.url(identifier: "item-1", starts: start)
        #expect(url?.absoluteString == "ical://ekevent/19700101T000000Z/item-1?method=show&options=more")
    }

    @Test func otherSectionDoesNotTouchTheCalendar() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        model.use(gate)
        model.show(section: .today)
        #expect(gate.reads == 0)
        #expect(gate.writes == 0)
        #expect(model.calendarLink == .notConnected)
    }

    @Test func missingAccessShowsDisconnectedAndDoesNotReadOrWrite() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .denied
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarLink == .notConnected)
        #expect(gate.reads == 0)
        #expect(gate.writes == 0)
        model.createCalendarEvent()
        model.editCalendarEvent(gate.events[0].id)
        model.removeCalendarEvent(gate.events[0].id)
        #expect(gate.writes == 0)
        #expect(gate.screens.isEmpty)
        #expect(gate.events.count == 1)
        #expect(model.mainScreenKind == nil)
    }

    @Test func askingDoesNotReadUntilAccessIsFull() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .notDetermined
        model.use(gate)
        model.show(section: .calendar)
        #expect(gate.reads == 0)
        #expect(model.calendarLink == .notConnected)
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        model.loadCalendar()
        #expect(gate.reads == 1)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.calendars.map(\.title) == ["Дом"])
        #expect(picture.events.isEmpty)
    }

    @Test func openDayShowsTheSameCalendarsAndEvents() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [
            AvedoCalendar(id: "home", title: "Дом"),
            AvedoCalendar(id: "work", title: "Работа"),
        ]
        gate.events = [event(title: "План", hour: 10)]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.calendars.map(\.title) == ["Дом", "Работа"])
        #expect(picture.events.map(\.title) == ["План"])
        #expect(gate.reads == 1)
    }

    @Test func rereadShowsAChangeMadeOutsideTheAvedo() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        let moved = Calendar.current.date(bySettingHour: 15, minute: 30, second: 0, of: day()) ?? day()
        gate.events[0].title = "Перенесено"
        gate.events[0].starts = moved
        gate.events[0].ends = moved.addingTimeInterval(3600)
        model.loadCalendar()
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.events.map(\.title) == ["Перенесено"])
        #expect(picture.events.first?.starts == moved)
    }

    @Test func deniedAccessReportsItsReasonInStatus() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .denied
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarIssue == .denied)
        #expect(model.calendarChecking == false)
        let status = model.calendarStatus
        #expect(status.connected == false)
        #expect(status.issue == .denied)
        #expect(status.calendars == 0)
        #expect(status.events == 0)
        #expect(status.lastLoaded == nil)
        #expect(status.checking == false)
        #expect(CalendarIssue.denied.title == "Нет доступа к «Календарю»")
        #expect(CalendarIssue.denied.needsAccessSettings)
        #expect(CalendarIssue.denied.isConnectionFailure)
        #expect(!CalendarIssue.noCalendars.isConnectionFailure)
        #expect(gate.requests.last?.access == true)
    }

    @Test func unrequestedAccessIsItsOwnReason() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .notDetermined
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarIssue == .notDetermined)
        #expect(model.calendarLink == .notConnected)
        #expect(model.calendarStatus.connected == false)
        #expect(CalendarIssue.notDetermined.title == "Календарь не подключён")
        #expect(!CalendarIssue.notDetermined.needsAccessSettings)
        #expect(CalendarIssue.notDetermined.isConnectionFailure)
    }

    @Test func emptyCalendarListIsNoCalendarsNotConnected() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = []
        gate.events = [event(title: "План", hour: 10)]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarIssue == .noCalendars)
        #expect(model.calendarLink == .notConnected)
        #expect(!model.calendarStatus.connected)
        #expect(model.calendarStatus.issue == .noCalendars)
        #expect(CalendarIssue.noCalendars.title == "В Календаре нет календарей")
        #expect(model.calendarStatus.lastLoaded == nil)
    }

    @Test func failedReadKeepsTheReasonAndItsText() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .failed("Хранилище календаря недоступно")
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarIssue == .failed("Хранилище календаря недоступно"))
        #expect(model.calendarIssue?.title == "Не удалось прочитать календарь")
        #expect(model.calendarIssue?.message == "Хранилище календаря недоступно")
        #expect(model.calendarStatus.connected == false)
        #expect(CalendarIssue.failed("").message.isEmpty == false)
    }

    @Test func failedRefreshKeepsTheLastShownDay() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        let loaded = model.calendarLastLoaded
        #expect(loaded != nil)
        #expect(model.calendarIssue == nil)

        gate.access = .denied
        model.loadCalendar()
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("последний день потерялся после ошибки")
            return
        }
        #expect(picture.events.map(\.title) == ["План"])
        #expect(model.calendarIssue == .denied)
        #expect(model.calendarLastLoaded == loaded)
        #expect(model.calendarStatus.connected)
        #expect(model.calendarStatus.issue == .denied)
    }

    @Test func checkingCoversTheGapBeforeTheFirstAnswer() {
        let model = model()
        let gate = RangeCalendar()
        gate.holdResponses = true
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarChecking)
        #expect(model.calendarLink == .notConnected)
        #expect(model.calendarIssue == nil)
        #expect(model.calendarStatus.checking)
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.release(0)
        #expect(!model.calendarChecking)
        #expect(model.calendarStatus.connected)
        #expect(model.calendarIssue == nil)
        #expect(!model.calendarStatus.checking)
    }

    @Test func statusSummaryUsesTheShownDay() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [
            AvedoCalendar(id: "home", title: "Дом"),
            AvedoCalendar(id: "work", title: "Работа"),
        ]
        gate.events = [
            event(title: "План", hour: 10, identifier: "item-1"),
            event(title: "Созвон", hour: 11, identifier: "item-2"),
        ]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        let status = model.calendarStatus
        #expect(status.connected)
        #expect(status.calendars == 2)
        #expect(status.events == 2)
        #expect(status.issue == nil)
        #expect(status.lastLoaded != nil)
    }

    @Test func activationRecheckConnectsAfterPermissionIsGrantedWithoutPrompting() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .denied
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        #expect(model.calendarIssue == .denied)

        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        model.notifyCalendarAppBecameActive()
        #expect(gate.requests.last?.access == false)
        #expect(gate.requests.last?.force == false)
        #expect(model.calendarStatus.connected)
        #expect(model.calendarIssue == nil)
    }

    @Test func activationDoesNotReadCalendarInUnrelatedIdleSection() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        model.use(gate)
        model.show(section: .today)
        model.notifyCalendarAppBecameActive()
        #expect(gate.requests.isEmpty)
    }

    @Test func recheckCalendarWorksOutsideTheCalendarSection() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .denied
        model.use(gate)
        model.show(section: .today)
        model.recheckCalendar()
        #expect(gate.requests.count == 1)
        #expect(gate.requests.last?.access == true)
        #expect(gate.requests.last?.force == true)
        #expect(model.calendarIssue == .denied)

        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        model.showCalendar(day: day())
        model.recheckCalendar()
        #expect(gate.requests.count == 2)
        let status = model.calendarStatus
        #expect(status.connected)
        #expect(status.calendars == 1)
        #expect(status.events == 1)
        #expect(status.lastLoaded != nil)
        #expect(model.calendarIssue == nil)
        #expect(model.place.section == .today)
    }

    @Test func createOpensTheSystemScreenAndDoesNotWriteATaskFile() {
        let model = model()
        let before = model.cards
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        model.createCalendarEvent()
        #expect(gate.writes == 1)
        #expect(gate.events.count == 1)
        #expect(gate.screens.count == 1)
        #expect(gate.screens[0].url.absoluteString.contains("method=show"))
        #expect(gate.screens[0].url.absoluteString.contains("options=more"))
        #expect(model.cards == before)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.events.count == 1)
    }

    @Test func editOpensTheSystemScreenWithoutWriting() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        let item = event(title: "План", hour: 10)
        gate.events = [item]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        let writes = gate.writes
        model.editCalendarEvent(item.id)
        #expect(gate.writes == writes)
        #expect(gate.screens.count == 1)
        #expect(gate.screens[0].url.absoluteString.contains("item-1"))
        #expect(gate.screens[0].url.absoluteString.contains("method=show"))
        #expect(gate.events.map(\.title) == ["План"])
    }

    @Test func deleteRemovesTheOccurrenceAndDeniedDeleteDoesNot() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        let item = event(title: "План", hour: 10)
        gate.events = [item]
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        model.removeCalendarEvent(item.id)
        #expect(gate.events.isEmpty)
        #expect(gate.writes == 1)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.events.isEmpty)

        gate.access = .denied
        gate.events = [item]
        model.removeCalendarEvent(item.id)
        #expect(gate.events.count == 1)
        #expect(gate.writes == 1)
    }

    @Test func dayPlanReadsFifteenDaysInOneRangeRequest() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let gate = RangeCalendar()
        let now = day()
        gate.events = [event(title: "Созвон", hour: 10)]
        model.use(gate)
        model.loadDayPlan(now: now)
        #expect(gate.requests.count == 1)
        #expect(gate.requests.first?.days.count == 15)
        #expect(gate.requests.first?.access == false)
        #expect(gate.requests.first?.force == false)
        let plan = model.dayPlan(now: now)
        #expect(plan.isToday)
        #expect(plan.meetings.map(\.title) == ["Созвон"])
    }

    @Test func dayPlanFindsUpcomingDayFromTheSameRange() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let gate = RangeCalendar()
        let now = day()
        let later = Calendar.current.date(byAdding: .day, value: 2, to: now) ?? now
        gate.events = [event(title: "Созвон", hour: 11, on: later)]
        model.use(gate)
        model.loadDayPlan(now: now)
        #expect(gate.requests.count == 1)
        #expect(gate.requests.first?.days.count == 15)
        let plan = model.dayPlan(now: now)
        #expect(!plan.isToday)
        #expect(Calendar.current.isDate(plan.day, inSameDayAs: later))
        #expect(plan.meetings.map(\.title) == ["Созвон"])
    }

    @Test func dayPlanWithoutAccessShowsTasksOnlyAndDoesNotAsk() {
        let model = model()
        let gate = RangeCalendar()
        gate.access = .denied
        let now = day()
        model.use(gate)
        model.loadDayPlan(now: now)
        #expect(gate.requests.count == 1)
        #expect(gate.requests.first?.days == [now])
        #expect(gate.requests.first?.access == false)
        let plan = model.dayPlan(now: now)
        #expect(plan.isToday)
        #expect(plan.tasks.map(\.id) == ["C-1"])
        #expect(plan.meetings.isEmpty)
    }

    @Test func stalePlanRangeDoesNotOverwriteANewerPlan() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let gate = RangeCalendar()
        gate.holdResponses = true
        let now = day()
        model.use(gate)
        model.loadDayPlan(now: now)
        model.loadDayPlan(now: now)
        #expect(gate.requests.count == 2)
        gate.events = [event(title: "Первый", hour: 10, on: now)]
        gate.release(0)
        #expect(model.dayPlan(now: now).isEmpty)
        let later = Calendar.current.date(byAdding: .day, value: 2, to: now) ?? now
        gate.events = [event(title: "Второй", hour: 11, on: later)]
        gate.release(1)
        let plan = model.dayPlan(now: now)
        #expect(plan.meetings.map(\.title) == ["Второй"])
        #expect(Calendar.current.isDate(plan.day, inSameDayAs: later))
    }

    @Test func staleCalendarDayDoesNotOverwriteTheNewDay() {
        let model = model()
        let gate = RangeCalendar()
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.holdResponses = true
        let target = day()
        let other = Calendar.current.date(byAdding: .day, value: 1, to: target) ?? target
        model.use(gate)
        model.showCalendar(day: target)
        model.show(section: .calendar)
        #expect(gate.requests.count == 1)
        #expect(gate.requests[0].days == CalendarWeek.days(containing: target))
        model.showCalendar(day: other)
        #expect(gate.requests.count == 2)
        #expect(gate.requests[1].days == CalendarWeek.days(containing: other))
        gate.events = [event(title: "Другой день", hour: 10, on: other)]
        gate.release(1)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.events.map(\.title) == ["Другой день"])
        gate.events = [event(title: "Старый день", hour: 10, on: target)]
        gate.release(0)
        guard case .connected(let after) = model.calendarLink else {
            Issue.record("календарь потерялся")
            return
        }
        #expect(after.events.map(\.title) == ["Другой день"])
        #expect(Calendar.current.isDate(after.day, inSameDayAs: other))
    }

    @Test func staleRefreshDoesNotOverwriteTheSameDay() {
        let model = model()
        let gate = RangeCalendar()
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.holdResponses = true
        let target = day()
        model.use(gate)
        model.showCalendar(day: target)
        model.show(section: .calendar)
        model.loadCalendar()
        #expect(gate.requests.count == 2)
        #expect(gate.requests[1].force == true)
        gate.events = [event(title: "Старое", hour: 10, on: target)]
        gate.release(0)
        #expect(model.calendarLink == .notConnected)
        gate.events = [event(title: "Новое", hour: 10, on: target)]
        gate.release(1)
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(picture.events.map(\.title) == ["Новое"])
    }

    @Test func weekDaysStartOnMondayAndCoverSevenDays() {
        let calendar = Calendar.current
        let tuesday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12)) ?? Date()
        let days = CalendarWeek.days(containing: tuesday, calendar: calendar)
        #expect(days.count == 7)
        #expect(days.map { calendar.component(.weekday, from: $0) } == [2, 3, 4, 5, 6, 7, 1])
        let monday = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28)) ?? tuesday
        let sunday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 3)) ?? tuesday
        #expect(calendar.isDate(days[0], inSameDayAs: monday))
        #expect(calendar.isDate(days[6], inSameDayAs: sunday))
        #expect(!CalendarWeek.isWeekend(days[0]))
        #expect(!CalendarWeek.isWeekend(days[4]))
        #expect(CalendarWeek.isWeekend(days[5]))
        #expect(CalendarWeek.isWeekend(days[6]))
    }

    @Test func calendarLoadReadsWholeWeekAndKeepsDaysForDots() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .full
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        let target = day()
        let week = CalendarWeek.days(containing: target)
        let wednesday = Calendar.current.date(byAdding: .day, value: 2, to: week[0]) ?? week[0]
        gate.events = [event(title: "Другой день", hour: 12, on: wednesday, identifier: "item-2")]
        model.showCalendar(day: target)
        model.use(gate)
        model.show(section: .calendar)
        #expect(gate.requests.count == 1)
        #expect(gate.requests[0].days == week)
        #expect(gate.requests[0].access == true)
        #expect(model.calendarDays[wednesday]?.events.map(\.title) == ["Другой день"])
        guard case .connected(let picture) = model.calendarLink else {
            Issue.record("календарь не открылся")
            return
        }
        #expect(Calendar.current.isDate(picture.day, inSameDayAs: target))
        #expect(picture.events.isEmpty)
    }

    @Test func weekLoadDoesNotReadOutsideCalendarSection() {
        let model = model()
        let gate = FakeCalendar()
        gate.access = .denied
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .today)
        #expect(gate.requests.isEmpty)
        model.show(section: .calendar)
        #expect(gate.requests.count == 1)
        #expect(gate.requests[0].access == true)
        #expect(gate.requests[0].days.count == 7)
        #expect(gate.reads == 0)
        model.show(section: .today)
        model.showCalendar(day: day())
        #expect(gate.requests.count == 1)
        #expect(gate.reads == 0)
    }

    @Test func dayCacheKeepsPictureWithinTTLAndExpiresAfterIt() {
        let start = Date(timeIntervalSince1970: 1_000)
        let picture = CalendarDay(
            day: start,
            calendars: [AvedoCalendar(id: "home", title: "Дом")],
            events: [AvedoEvent(
                id: "e1",
                calendarID: "home",
                calendarTitle: "Дом",
                title: "План",
                starts: start,
                ends: start.addingTimeInterval(3600),
                allDay: false
            )]
        )
        var cache = CalendarDayCache(ttl: 60)
        cache.store(picture, for: start, at: start)
        #expect(cache.picture(for: start, now: start.addingTimeInterval(30)) == picture)
        #expect(cache.picture(for: start, now: start.addingTimeInterval(60)) == nil)
        #expect(cache.isEmpty)
        cache.store(picture, for: start, at: start)
        cache.remove(day: start)
        #expect(cache.picture(for: start, now: start.addingTimeInterval(1)) == nil)
        cache.store(picture, for: start, at: start)
        cache.invalidate()
        #expect(cache.isEmpty)
    }

    @Test func reopeningTheCalendarWithinTTLDoesNotQueryAgain() {
        let clock = TestClock()
        let gate = CachedRangeCalendar(clock: clock)
        gate.calendars = [AvedoCalendar(id: "home", title: "Дом")]
        gate.events = [event(title: "План", hour: 10)]
        let model = model()
        model.showCalendar(day: day())
        model.use(gate)
        model.show(section: .calendar)
        #expect(gate.queries == 1)
        model.show(section: .tasks)
        model.show(section: .calendar)
        #expect(gate.queries == 1)
        model.loadCalendar()
        #expect(gate.queries == 2)
        clock.advance(61)
        model.show(section: .tasks)
        model.show(section: .calendar)
        #expect(gate.queries == 3)
    }
}

@MainActor
private final class RangeCalendar: CalendarStoring {
    enum Access {
        case full
        case denied
    }

    struct Request {
        let days: [Date]
        let access: Bool
        let force: Bool
    }

    var access: Access = .full
    var calendars: [AvedoCalendar] = []
    var events: [AvedoEvent] = []
    private(set) var requests: [Request] = []
    var holdResponses = false
    private var pending: [(days: [Date], update: @MainActor (CalendarLoadResult) -> Void)] = []

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        let calendar = Calendar.current
        let normalized = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        requests.append(Request(days: normalized, access: requestsAccess, force: force))
        if holdResponses {
            pending.append((normalized, update))
            return
        }
        deliver(days: normalized, access: access, update: update)
    }

    func release(_ index: Int, access: Access? = nil) {
        guard pending.indices.contains(index) else { return }
        let item = pending[index]
        pending[index] = (days: [], update: { _ in })
        deliver(days: item.days, access: access ?? self.access, update: item.update)
    }

    private func deliver(
        days: [Date],
        access: Access,
        update: @MainActor (CalendarLoadResult) -> Void
    ) {
        guard access == .full else {
            update(.failure(.denied))
            return
        }
        var result: [Date: CalendarDay] = [:]
        for day in days {
            let bounds = Self.bounds(day)
            let visible = events
                .filter { $0.starts < bounds.end && $0.ends > bounds.start }
                .sorted { $0.starts < $1.starts }
            result[day] = CalendarDay(day: bounds.start, calendars: calendars, events: visible)
        }
        update(.days(result))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? { nil }
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? { nil }
    func remove(eventID: String, on day: Date) -> Bool { false }

    private static func bounds(_ day: Date) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }
}

@MainActor
private final class CachedRangeCalendar: CalendarStoring {
    var access = true
    var calendars: [AvedoCalendar] = []
    var events: [AvedoEvent] = []
    private(set) var queries = 0
    private var cache = CalendarDayCache(ttl: 60)
    private let clock: TestClock

    init(clock: TestClock) {
        self.clock = clock
    }

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        _ = requestsAccess
        guard access else {
            update(.failure(.denied))
            return
        }
        let calendar = Calendar.current
        let normalized = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        let now = clock.now
        var result: [Date: CalendarDay] = [:]
        var missing: [Date] = []
        for day in normalized {
            if force {
                cache.remove(day: day)
                missing.append(day)
            } else if let picture = cache.picture(for: day, now: now) {
                result[day] = picture
            } else {
                missing.append(day)
            }
        }
        if !missing.isEmpty {
            queries += 1
            for day in missing {
                let bounds = Self.bounds(day)
                let visible = events
                    .filter { $0.starts < bounds.end && $0.ends > bounds.start }
                    .sorted { $0.starts < $1.starts }
                let picture = CalendarDay(day: bounds.start, calendars: calendars, events: visible)
                cache.store(picture, for: day, at: now)
                result[day] = picture
            }
        }
        update(.days(result))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? { nil }
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? { nil }
    func remove(eventID: String, on day: Date) -> Bool { false }

    private static func bounds(_ day: Date) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: day)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        return (start, end)
    }
}

private final class TestClock: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_000_000)

    func advance(_ seconds: TimeInterval) {
        now = now.addingTimeInterval(seconds)
    }
}
