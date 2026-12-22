import Foundation

public enum DeskDateText {
    public static let dateTime = Date.FormatStyle(date: .abbreviated, time: .shortened)
    public static let time = Date.FormatStyle(date: .omitted, time: .shortened)
    public static let longDate = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)

    public static func calendarWhen(_ event: DeskEvent) -> String {
        if event.allDay { return "Весь день" }
        return "\(event.starts.formatted(time))–\(event.ends.formatted(time))"
    }

    public static func dayPlanWhen(_ event: DeskEvent) -> String {
        if event.allDay { return "весь день" }
        return "\(event.starts.formatted(time))–\(event.ends.formatted(time))"
    }
}

extension DeskModel {
    public func loadDayPlan(now: Date = Date()) {
        dayPlanToken += 1
        let token = dayPlanToken
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tasks = dayPlanTasks(now: now, calendar: calendar)
        guard let calendarStore else {
            planDay = tasks.isEmpty ? nil : today
            planEvents = []
            return
        }
        let offsets = tasks.isEmpty ? Array(0 ... 14) : [0]
        let days = offsets.map { offset in
            calendar.date(byAdding: .day, value: offset, to: today).map { calendar.startOfDay(for: $0) } ?? today
        }
        calendarStore.load(days: days, requestsAccess: false, force: false) { [weak self] pictures in
            guard let self, self.dayPlanToken == token else { return }
            guard let pictures else {
                self.planDay = tasks.isEmpty ? nil : today
                self.planEvents = []
                return
            }
            let todayEvents = pictures[today]?.events ?? []
            if !tasks.isEmpty || !todayEvents.isEmpty {
                self.planDay = today
                self.planEvents = todayEvents
                return
            }
            for day in days.dropFirst() {
                guard let events = pictures[day]?.events, !events.isEmpty else { continue }
                self.planDay = day
                self.planEvents = events
                return
            }
            self.planDay = nil
            self.planEvents = []
        }
    }

    public func dayPlan(now: Date = Date(), calendar: Calendar = .current) -> DayPlan {
        let today = calendar.startOfDay(for: now)
        if let cached = dayPlanCache,
           cached.today == today,
           cached.cardsVersion == cardsVersion,
           cached.planDay == planDay,
           cached.planEventsVersion == planEventsVersion {
            return cached.plan
        }
        dayPlanBuilds += 1
        let day = planDay ?? today
        let isToday = calendar.isDate(day, inSameDayAs: today)
        var entries: [DayPlanEntry] = []
        if isToday {
            entries += dayPlanTasks(now: now, calendar: calendar)
        }
        entries += planEvents.map { event in
            DayPlanEntry(
                id: event.id,
                kind: .meeting,
                title: event.title.isEmpty ? "Встреча" : event.title,
                detail: planTime(event)
            )
        }
        let plan = DayPlan(day: day, isToday: isToday, entries: entries)
        dayPlanCache = DayPlanCacheEntry(
            today: today,
            cardsVersion: cardsVersion,
            planDay: planDay,
            planEventsVersion: planEventsVersion,
            plan: plan
        )
        return plan
    }

    private func dayPlanTasks(now: Date, calendar: Calendar) -> [DayPlanEntry] {
        cards
            .filter { $0.column != .done && ($0.column == .back || $0.quadrant == 1) }
            .map { card in
                DayPlanEntry(
                    id: card.id,
                    kind: .task,
                    title: card.title,
                    detail: card.column == .back ? "вернулась · \(card.id)" : "квадрант 1 · \(card.id)"
                )
            }
    }

    private func planTime(_ event: DeskEvent) -> String {
        DeskDateText.dayPlanWhen(event)
    }

    public func showCalendar(day: Date) {
        calendarDay = Calendar.current.startOfDay(for: day)
        if place.section == .calendar {
            loadCalendar(force: false)
        }
    }

    public func loadCalendar(force: Bool = true) {
        guard place.section == .calendar else { return }
        guard let calendarStore else {
            calendarLink = .notConnected
            return
        }
        let day = calendarDay
        calendarToken += 1
        let token = calendarToken
        calendarStore.load(days: [day], requestsAccess: true, force: force) { [weak self] pictures in
            guard let self, self.calendarDay == day, self.calendarToken == token else { return }
            if let picture = pictures?[Calendar.current.startOfDay(for: day)] {
                self.calendarLink = .connected(picture)
            } else {
                self.calendarLink = .notConnected
            }
        }
    }

    public func createCalendarEvent() {
        guard place.section == .calendar else { return }
        guard calendarStore?.makeEvent(on: calendarDay) != nil else { return }
        loadCalendar(force: true)
    }

    public func editCalendarEvent(_ id: String) {
        guard place.section == .calendar else { return }
        _ = calendarStore?.screen(for: id, on: calendarDay)
    }

    public func removeCalendarEvent(_ id: String) {
        guard place.section == .calendar else { return }
        guard calendarStore?.remove(eventID: id, on: calendarDay) == true else { return }
        loadCalendar(force: true)
    }
}
