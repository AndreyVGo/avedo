import Foundation
import Testing
@testable import AvedoCore

/// Хранилище календаря, которое только считает обращения.
/// Если статистика начнёт загрузку при построении фактов, счётчик это покажет.
@MainActor
private final class CountingCalendar: CalendarStoring {
    private(set) var loads = 0

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        loads += 1
        update(.failure(.denied))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? { nil }
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? { nil }
    func remove(eventID: String, on day: Date) -> Bool { false }
}

/// Хранилище календаря, которое отдаёт заданные дни и считает обращения.
@MainActor
private final class LoadingCalendar: CalendarStoring {
    var calendars: [AvedoCalendar] = []
    var events: [AvedoEvent] = []
    private(set) var loads = 0

    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    ) {
        loads += 1
        let calendar = Calendar.current
        var result: [Date: CalendarDay] = [:]
        for start in Set(days.map({ calendar.startOfDay(for: $0) })) {
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
            let visible = events.filter { $0.starts < end && $0.ends > start }
            result[start] = CalendarDay(day: start, calendars: calendars, events: visible)
        }
        update(.days(result))
    }

    func makeEvent(on day: Date) -> CalendarScreenRequest? { nil }
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest? { nil }
    func remove(eventID: String, on day: Date) -> Bool { false }
}

/// Хранилище напоминаний, которое только считает обращения.
@MainActor
private final class CountingReminders: RemindersStoring {
    private(set) var loads = 0
    private(set) var requests = 0

    func loadList(
        named name: String,
        identifier: String?,
        update: @escaping @MainActor (RemindersLoadResult) -> Void
    ) {
        loads += 1
        update(.denied)
    }

    func create(
        _ reminder: AvedoReminder,
        inList listIdentifier: String,
        update: @escaping @MainActor (AvedoReminder?) -> Void
    ) {
        update(nil)
    }

    func update(_ reminder: AvedoReminder, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }

    func remove(
        identifier: String,
        inList listIdentifier: String,
        update: @escaping @MainActor (Bool) -> Void
    ) {
        update(false)
    }

    func requestAccess(_ update: @escaping @MainActor (Bool) -> Void) {
        requests += 1
        update(false)
    }
}

struct AnalyticsNativeSourcesTests {
    // MARK: - Фикстуры

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 2
        return calendar
    }

    private func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    private func date(_ iso: String) -> AnalyticsDate {
        AnalyticsDate(iso: iso)!
    }

    private func event(
        id: String,
        title: String,
        calendarID: String,
        calendarTitle: String,
        starts: Date,
        ends: Date,
        allDay: Bool = false
    ) -> AvedoEvent {
        AvedoEvent(
            id: id,
            calendarID: calendarID,
            calendarTitle: calendarTitle,
            title: title,
            starts: starts,
            ends: ends,
            allDay: allDay
        )
    }

    private func day(_ day: Date, events: [AvedoEvent], calendars: [AvedoCalendar] = []) -> CalendarDay {
        let start = calendar.startOfDay(for: day)
        return CalendarDay(day: start, calendars: calendars, events: events)
    }

    private var calendarDays: [Date: CalendarDay] {
        let work = AvedoCalendar(id: "work", title: "Работа")
        let personal = AvedoCalendar(id: "personal", title: "Личное")
        let first = moment(2026, 12, 24)
        let second = moment(2026, 12, 25)
        let meeting = event(
            id: "e-1",
            title: " Планёрка ",
            calendarID: "work",
            calendarTitle: " Работа ",
            starts: moment(2026, 12, 24, 9, 0),
            ends: moment(2026, 12, 24, 10, 30)
        )
        let call = event(
            id: "e-2",
            title: "Созвон",
            calendarID: "work",
            calendarTitle: "Работа",
            starts: moment(2026, 12, 24, 15, 0),
            ends: moment(2026, 12, 24, 17, 0)
        )
        let vacation = event(
            id: "e-3",
            title: "Отпуск",
            calendarID: "personal",
            calendarTitle: "Личное",
            starts: moment(2026, 12, 25),
            ends: moment(2026, 12, 26),
            allDay: true
        )
        // Планёрка попадает и в следующий день: событие должно остаться одним.
        return [
            calendar.startOfDay(for: first): day(first, events: [meeting, call], calendars: [work, personal]),
            calendar.startOfDay(for: second): day(second, events: [vacation, meeting], calendars: [work, personal]),
        ]
    }

    private var remindersSnapshot: RemindersListSnapshot {
        RemindersListSnapshot(
            listIdentifier: "list-avedo",
            listTitle: "Avedo",
            calendarIdentifier: "cal-avedo",
            reminders: [
                AvedoReminder(
                    identifier: "r-1",
                    title: "Позвонить",
                    notes: "До полудня",
                    completed: true,
                    priority: 1,
                    due: moment(2026, 12, 24)
                ),
                AvedoReminder(identifier: "r-2", title: "Отчёт", completed: false, priority: 5),
                AvedoReminder(
                    identifier: "r-3",
                    title: "Разобрать",
                    completed: false,
                    priority: 7,
                    due: moment(2027, 1, 5)
                ),
                AvedoReminder(identifier: "  ", title: "Без идентификатора", completed: false, priority: 0),
                AvedoReminder(identifier: "r-1", title: "Дубль", completed: false, priority: 0),
            ]
        )
    }

    private var calendarFields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.calendarEvents)
    }

    private var reminderFields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.reminders)
    }

    // MARK: - Календарь

    @Test func calendarFactsComeFromLoadedDays() {
        let records = AnalyticsFactsBuilder.calendarEventRecords(calendarDays, calendar: calendar)
        #expect(records.map(\.id) == ["e-1", "e-2", "e-3"])

        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        #expect(byID["e-1"]?.value("title") == .text("Планёрка"))
        #expect(byID["e-1"]?.value("calendar") == .reference(id: "work", title: "Работа"))
        #expect(byID["e-1"]?.value("starts") == .date(date("2026-12-24")))
        #expect(byID["e-1"]?.value("ends") == .date(date("2026-12-24")))
        #expect(byID["e-1"]?.value("allDay") == .bool(false))
        #expect(byID["e-1"]?.value("hours") == .number(1.5))

        #expect(byID["e-3"]?.value("allDay") == .bool(true))
        #expect(byID["e-3"]?.value("starts") == .date(date("2026-12-25")))
        #expect(byID["e-3"]?.value("ends") == .date(date("2026-12-26")))
        // У события «весь день» часов нет: длительность не отражает занятость.
        #expect(byID["e-3"]?.value("hours") == AnalyticsValue.none)
    }

    @Test func calendarAggregationsCountMeetingsAndHours() {
        let records = AnalyticsFactsBuilder.calendarEventRecords(calendarDays, calendar: calendar)

        #expect(
            AnalyticsEngine.aggregate(records, measure: .count, field: nil, fields: calendarFields)
                == .number(3)
        )
        #expect(
            AnalyticsEngine.aggregate(records, measure: .sum, field: "hours", fields: calendarFields)
                == .number(3.5)
        )
        #expect(
            AnalyticsEngine.aggregate(records, measure: .average, field: "hours", fields: calendarFields)
                == .number(1.75)
        )
        #expect(
            AnalyticsEngine.aggregate(records, measure: .distinct, field: "calendar", fields: calendarFields)
                == .number(2)
        )

        let byCalendar = AnalyticsEngine.group(records, by: "calendar", fields: calendarFields, measure: .count)
        #expect(byCalendar.map(\.label) == ["Работа", "Личное"])
        #expect(byCalendar.map(\.count) == [2, 1])

        let hoursByCalendar = AnalyticsEngine.group(
            records,
            by: "calendar",
            fields: calendarFields,
            measure: .sum,
            measureField: "hours"
        )
        let work = hoursByCalendar.first { $0.key == "work" }
        let personal = hoursByCalendar.first { $0.key == "personal" }
        #expect(work?.measure == .number(3.5))
        #expect(personal?.measure == AnalyticsValue.none)

        // Фильтр по дате начала работает на обычных полях каталога.
        let filtered = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "starts", op: .onDay, value: .date(date("2026-12-25")))]),
            fields: calendarFields
        )
        #expect(filtered.map(\.id) == ["e-3"])

        let allDayOnly = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "allDay", op: .isTrue)]),
            fields: calendarFields
        )
        #expect(allDayOnly.map(\.id) == ["e-3"])
    }

    // MARK: - Напоминания

    @Test func reminderFactsComeFromSnapshot() {
        let records = AnalyticsFactsBuilder.reminderRecords(remindersSnapshot, calendar: calendar)
        #expect(records.map(\.id) == ["r-1", "r-2", "r-3"])

        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        #expect(byID["r-1"]?.value("title") == .text("Позвонить"))
        #expect(byID["r-1"]?.value("notes") == .text("До полудня"))
        #expect(byID["r-1"]?.value("completed") == .bool(true))
        #expect(byID["r-1"]?.value("priority") == .reference(id: "1", title: "Высокий"))
        #expect(byID["r-1"]?.value("due") == .date(date("2026-12-24")))

        #expect(byID["r-2"]?.value("notes") == AnalyticsValue.none)
        #expect(byID["r-2"]?.value("completed") == .bool(false))
        #expect(byID["r-2"]?.value("priority") == .reference(id: "5", title: "Средний"))
        // Срок не выдумывается: у напоминания без срока поле пустое.
        #expect(byID["r-2"]?.value("due") == AnalyticsValue.none)

        // Приоритет 7 нормализуется до низкого, как в синхронизации задач.
        #expect(byID["r-3"]?.value("priority") == .reference(id: "9", title: "Низкий"))
        #expect(byID["r-3"]?.value("due") == .date(date("2027-01-05")))
    }

    @Test func reminderAggregationsByCompletionAndPriority() {
        let records = AnalyticsFactsBuilder.reminderRecords(remindersSnapshot, calendar: calendar)

        #expect(
            AnalyticsEngine.aggregate(records, measure: .count, field: nil, fields: reminderFields)
                == .number(3)
        )

        let byCompleted = AnalyticsEngine.group(records, by: "completed", fields: reminderFields, measure: .count)
        let done = byCompleted.first { $0.key == "true" }
        let open = byCompleted.first { $0.key == "false" }
        #expect(done?.count == 1)
        #expect(open?.count == 2)

        let byPriority = AnalyticsEngine.group(records, by: "priority", fields: reminderFields, measure: .count)
        #expect(byPriority.map(\.label) == ["Высокий", "Средний", "Низкий"])
        #expect(byPriority.map(\.count) == [1, 1, 1])
        #expect(byPriority.map(\.measure) == [.number(1), .number(1), .number(1)])

        let openOnly = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "completed", op: .isFalse)]),
            fields: reminderFields
        )
        #expect(openOnly.map(\.id) == ["r-2", "r-3"])

        // Срок фильтруется и группируется как дата; записи без срока остаются пустыми.
        let byMonth = AnalyticsEngine.group(
            records,
            by: "due",
            fields: reminderFields,
            granularity: .month,
            measure: .count
        )
        #expect(byMonth.map(\.key) == ["2026-12", "", "2027-01"])
        let decemberOnly = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "due", op: .thisMonth)]),
            fields: reminderFields,
            now: moment(2026, 12, 24, 12)
        )
        #expect(decemberOnly.map(\.id) == ["r-1"])
    }

    // MARK: - Пустые данные

    @Test func sourcesAreEmptyWithoutLoadedData() {
        #expect(AnalyticsFactsBuilder.calendarEventRecords([:]).isEmpty)
        #expect(AnalyticsFactsBuilder.reminderRecords(nil).isEmpty)
        #expect(AnalyticsFactsBuilder.reminderRecords(
            RemindersListSnapshot(
                listIdentifier: "list-avedo",
                listTitle: "Avedo",
                calendarIdentifier: "cal-avedo",
                reminders: []
            )
        ).isEmpty)

        let facts = AnalyticsFacts.empty
        for source in [AnalyticsSourceID.calendarEvents, AnalyticsSourceID.reminders] {
            #expect(facts.records(for: source)?.isEmpty == true)
            let report = AnalyticsReport(
                id: "r",
                title: "Пусто",
                source: source,
                columns: ["id", "title"]
            )
            let table = AnalyticsEngine.evaluate(
                report: report,
                facts: facts,
                calendar: calendar,
                now: moment(2026, 12, 24, 12)
            )
            #expect(table.rows.isEmpty)
            #expect(table.totalRows == 0)
            #expect(table.issues.isEmpty)
        }
    }

    // MARK: - Без побочных загрузок

    @Test @MainActor func buildingFactsDoesNotLoadCalendarOrReminders() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let calendar = CountingCalendar()
        let reminders = CountingReminders()
        model.use(calendar)
        // Таймер fallback выключен: тест не должен держать фоновый цикл.
        model.remindersFallbackInterval = 0
        model.use(reminders)

        #expect(model.analyticsSources.map(\.id).contains(AnalyticsSourceID.calendarEvents))
        #expect(model.analyticsSources.map(\.id).contains(AnalyticsSourceID.reminders))

        #expect(model.analyticsFacts.calendarEvents.isEmpty)
        #expect(model.analyticsFacts.reminders.isEmpty)
        #expect(model.analyticsRecords(for: AnalyticsSourceID.calendarEvents).isEmpty)
        #expect(model.analyticsRecords(for: AnalyticsSourceID.reminders).isEmpty)

        for source in [AnalyticsSourceID.calendarEvents, AnalyticsSourceID.reminders] {
            let table = model.analyticsTable(
                for: AnalyticsReport(id: "r", title: "Пусто", source: source, columns: ["id", "title"])
            )
            #expect(table.rows.isEmpty)
        }

        #expect(calendar.loads == 0)
        #expect(reminders.loads == 0)
        #expect(reminders.requests == 0)
    }

    @Test @MainActor func calendarSectionLoadFillsFactsWithoutAnalyticsLoading() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let fake = LoadingCalendar()
        let work = AvedoCalendar(id: "work", title: "Работа")
        fake.calendars = [work]
        let start = Calendar.current.date(
            from: DateComponents(year: 2026, month: 12, day: 24, hour: 9)
        )!
        fake.events = [
            AvedoEvent(
                id: "e-9",
                calendarID: work.id,
                calendarTitle: work.title,
                title: "Встреча",
                starts: start,
                ends: start.addingTimeInterval(3600),
                allDay: false
            ),
        ]
        model.use(fake)
        model.place.section = .calendar
        model.showCalendar(day: start)

        // Неделю прочитал сам раздел «Календарь».
        #expect(fake.loads == 1)
        #expect(model.calendarDays.count == 7)
        #expect(model.calendarDays.keys.contains { Calendar.current.isDate($0, inSameDayAs: start) })

        // Статистика берёт уже прочитанный день и не добавляет чтений.
        #expect(model.analyticsFacts.calendarEvents.count == 1)
        #expect(model.analyticsFacts.calendarEvents.first?.value("hours") == .number(1))
        #expect(fake.loads == 1)
    }

    // MARK: - Кэш и модель

    @Test @MainActor func modelBuildsFactsFromStoredCalendarAndReminders() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        #expect(model.analyticsFacts.calendarEvents.isEmpty)
        #expect(model.analyticsFactsBuilds == 1)

        model.calendarDays = calendarDays
        #expect(model.analyticsFacts.calendarEvents.count == 3)
        #expect(model.analyticsFactsBuilds == 2)

        // Повторное чтение без изменений кэш не пересобирает.
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == 2)

        model.remindersSnapshot = remindersSnapshot
        #expect(model.analyticsFacts.reminders.count == 3)
        #expect(model.analyticsFactsBuilds == 3)

        let meetings = model.analyticsTable(
            for: AnalyticsReport(
                id: "r",
                title: "Встречи",
                source: AnalyticsSourceID.calendarEvents,
                filter: .and([AnalyticsCondition(field: "allDay", op: .isFalse)]),
                columns: ["title", "calendar", "hours"],
                sort: [AnalyticsSort(field: "title")]
            )
        )
        #expect(meetings.rows.map(\.recordID) == ["e-1", "e-2"])
        #expect(meetings.rows.first?.cells == [
            .text("Планёрка"),
            .reference(id: "work", title: "Работа"),
            .number(1.5),
        ])

        let openReminders = model.analyticsTable(
            for: AnalyticsReport(
                id: "r2",
                title: "Открытые",
                source: AnalyticsSourceID.reminders,
                filter: .and([AnalyticsCondition(field: "completed", op: .isFalse)]),
                columns: ["title", "priority"]
            )
        )
        #expect(openReminders.rows.count == 2)
        #expect(openReminders.issues.isEmpty)
    }
}
