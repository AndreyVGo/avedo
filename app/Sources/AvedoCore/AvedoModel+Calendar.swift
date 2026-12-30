import Foundation

public enum AvedoDateText {
    public static let dateTime = Date.FormatStyle(date: .abbreviated, time: .shortened)
    public static let time = Date.FormatStyle(date: .omitted, time: .shortened)
    public static let longDate = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide)

    /// Длинная дата с заглавной первой буквой: «Понедельник, 29 декабря».
    public static func longDateTitle(_ date: Date = Date()) -> String {
        let text = date.formatted(longDate)
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }

    public static func calendarWhen(_ event: AvedoEvent) -> String {
        if event.allDay { return "Весь день" }
        return "\(event.starts.formatted(time))–\(event.ends.formatted(time))"
    }

    public static func dayPlanWhen(_ event: AvedoEvent) -> String {
        if event.allDay { return "весь день" }
        return "\(event.starts.formatted(time))–\(event.ends.formatted(time))"
    }

    /// Заголовок выбранного дня: «29 декабря 2026» (без «г.» в русской локали).
    public static func calendarDayTitle(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        if locale.identifier.lowercased().hasPrefix("ru") {
            formatter.dateFormat = "d MMMM yyyy"
        } else {
            formatter.setLocalizedDateFormatFromTemplate("dMMMMy")
        }
        return formatter.string(from: date)
    }

    /// День недели выбранного дня: «вторник».
    public static func calendarWeekday(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }

    /// Короткое имя дня недели для недельной полосы: «вт» / «Tue».
    public static func calendarShortWeekday(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "EE"
        let text = formatter.string(from: date)
        return locale.identifier.lowercased().hasPrefix("ru") ? text.lowercased() : text
    }
}

extension AvedoModel {
    /// Сколько уже прочитанных дней календаря модель держит в памяти.
    static let calendarDayMemoryLimit = 366

    /// Дни, которые нельзя вытеснять: сегодня, день раздела «Календарь» и день плана.
    /// Остальные дни вытесняются по старшинству.
    var calendarDaysToKeep: Set<Date> {
        let calendar = Calendar.current
        var keep: Set<Date> = [calendar.startOfDay(for: Date())]
        keep.insert(calendar.startOfDay(for: calendarDay))
        if let planDay {
            keep.insert(calendar.startOfDay(for: planDay))
        }
        return keep
    }

    /// Оставляет не больше `limit` дней, вытесняя самые старые из разрешённых.
    /// Защищённые дни остаются, даже если из-за них словарь больше лимита.
    static func prunedCalendarDays(
        _ days: [Date: CalendarDay],
        limit: Int,
        keeping keep: Set<Date>
    ) -> [Date: CalendarDay] {
        guard limit > 0, days.count > limit else { return days }
        var pruned = days
        var excess = days.count - limit
        for key in days.keys.sorted() where excess > 0 {
            guard !keep.contains(key) else { continue }
            pruned.removeValue(forKey: key)
            excess -= 1
        }
        return pruned
    }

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
        AvedoPerf.mark("today.calendar.begin")
        let offsets = tasks.isEmpty ? Array(0 ... 14) : [0]
        let days = offsets.map { offset in
            calendar.date(byAdding: .day, value: offset, to: today).map { calendar.startOfDay(for: $0) } ?? today
        }
        calendarStore.load(days: days, requestsAccess: false, force: false) { [weak self] result in
            guard let self, self.dayPlanToken == token else { return }
            guard case .days(let pictures) = result else {
                AvedoPerf.mark("today.calendar.end error")
                self.planDay = tasks.isEmpty ? nil : today
                self.planEvents = []
                return
            }
            AvedoPerf.mark("today.calendar.end days=\(pictures.count)")
            self.rememberCalendarDays(pictures)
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
                    detail: card.column == .back ? "вернулась" : "квадрант 1"
                )
            }
    }

    private func planTime(_ event: AvedoEvent) -> String {
        AvedoDateText.dayPlanWhen(event)
    }

    public func showCalendar(day: Date) {
        calendarDay = Calendar.current.startOfDay(for: day)
        if place.section == .calendar {
            loadCalendar(force: false)
        }
    }

    public func loadCalendar(force: Bool = true) {
        guard place.section == .calendar else { return }
        startCalendarLoad(force: force, requestsAccess: true, origin: .calendarSection)
    }

    /// Повторная проверка из настроек, с экрана без доступа и по плашке «Показаны данные на…».
    /// Не зависит от открытого раздела, чтобы кнопка работала из «Настроек».
    public func recheckCalendar() {
        guard !calendarChecking else { return }
        startCalendarLoad(force: true, requestsAccess: true, origin: .status)
    }

    /// Запрос доступа и загрузка текущего дня из настроек или экрана календаря.
    /// Не зависит от выбранного раздела, чтобы кнопку «Подключить календарь»
    /// можно было нажать из настроек.
    public func connectCalendar() {
        recheckCalendar()
    }

    /// Возврат в приложение: если календарь открыт, настройки видны или ранее
    /// была ошибка доступа, перечитываем статус без нового системного запроса.
    /// Если владелец уже выдал разрешение в системных настройках, календарь
    /// подключается сам; если нет — причина обновляется без лишнего диалога.
    public func notifyCalendarAppBecameActive() {
        guard calendarStore != nil, !calendarChecking else { return }
        let relevant = place.section == .calendar || place.section == .setup || calendarIssue != nil
        guard relevant else { return }
        let origin: CalendarLoadOrigin = place.section == .calendar ? .calendarSection : .status
        startCalendarLoad(force: false, requestsAccess: false, origin: origin)
    }

    /// Встречи на сегодня из уже загруженного календаря (для сводки «Сегодня»):
    /// не запускает новое чтение и не запрашивает доступ.
    public func todayMeetingEntries(now: Date = Date(), calendar: Calendar = .current) -> [DayPlanEntry] {
        let today = calendar.startOfDay(for: now)
        let events: [AvedoEvent]
        if let day = calendarDays[today] {
            events = day.events
        } else if case .connected(let day) = calendarLink, calendar.isDate(day.day, inSameDayAs: today) {
            events = day.events
        } else {
            events = []
        }
        return events.sorted { $0.starts < $1.starts }.map { event in
            DayPlanEntry(
                id: event.id,
                kind: .meeting,
                title: event.title.isEmpty ? deskLocalized("Встреча") : event.title,
                detail: AvedoDateText.dayPlanWhen(event)
            )
        }
    }

    /// Сводка для настроек: подключение, календари, события дня, время последней загрузки.
    public var calendarStatus: CalendarStatus {
        var status = CalendarStatus(
            issue: calendarIssue,
            lastLoaded: calendarLastLoaded,
            checking: calendarChecking
        )
        if case .connected(let day) = calendarLink {
            status.connected = true
            status.calendars = day.calendars.count
            status.events = day.events.count
            if status.issue == .noCalendars {
                status.issue = nil
            }
        }
        return status
    }

    private enum CalendarLoadOrigin {
        /// Чтение для раздела «Календарь»: ответ применяется, только пока раздел открыт.
        case calendarSection
        /// Чтение для настроек и повторной проверки: раздел может быть любым.
        case status
    }

    /// Единый путь чтения календаря: признак проверки, запрос в хранилище, применение ответа.
    private func startCalendarLoad(force: Bool, requestsAccess: Bool, origin: CalendarLoadOrigin) {
        guard let calendarStore else {
            calendarChecking = false
            calendarIssue = .failed("")
            if case .connected = calendarLink {} else {
                calendarLink = .notConnected
            }
            return
        }
        calendarToken += 1
        let token = calendarToken
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: calendarDay)
        let days = CalendarWeek.days(containing: day, calendar: calendar)
        calendarChecking = true
        AvedoPerf.mark("calendar.load.begin")
        calendarStore.load(days: days, requestsAccess: requestsAccess, force: force) { [weak self] result in
            guard let self, self.calendarToken == token else { return }
            self.calendarChecking = false
            if case .calendarSection = origin, self.place.section != .calendar { return }
            self.applyCalendarLoad(result, day: day)
            AvedoPerf.mark("calendar.load.end")
        }
    }

    /// Применяет результат чтения. При сбое уже показанный день не стирается:
    /// владелец видит причину и пометку, что данные устарели.
    private func applyCalendarLoad(_ result: CalendarLoadResult, day: Date) {
        switch result {
        case .days(let pictures):
            rememberCalendarDays(pictures)
            guard let picture = pictures[day] else {
                calendarIssue = .failed("")
                if case .connected = calendarLink {} else {
                    calendarLink = .notConnected
                }
                return
            }
            guard !picture.calendars.isEmpty else {
                calendarIssue = .noCalendars
                calendarLink = .notConnected
                return
            }
            calendarLink = .connected(picture)
            calendarIssue = nil
            calendarLastLoaded = Date()
        case .failure(let issue):
            calendarIssue = issue
            guard case .connected = calendarLink else {
                calendarLink = .notConnected
                return
            }
        }
    }

    /// Запоминает уже прочитанные дни для статистики: снимок дня по его началу.
    /// Сама по себе ничего не читает и приложение не запускает.
    func rememberCalendarDays(_ pictures: [Date: CalendarDay]) {
        guard !pictures.isEmpty else { return }
        let calendar = Calendar.current
        var next = calendarDays
        var changed = false
        for (day, picture) in pictures {
            let key = calendar.startOfDay(for: day)
            guard next[key] != picture else { continue }
            next[key] = picture
            changed = true
        }
        if changed {
            calendarDays = next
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
