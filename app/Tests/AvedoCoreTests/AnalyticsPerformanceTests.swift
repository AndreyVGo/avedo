import Foundation
import Testing
@testable import AvedoCore

/// Память календаря и кэши аналитики: чтение фактов не зависит от размера
/// индексов, вытеснение дней не теряет показанный день, число строк отчётов
/// не пересчитывается на каждую перерисовку.
@MainActor
struct AnalyticsPerformanceTests {
    // MARK: - Фикстуры

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    private func moment(_ offsetDays: Int, from base: Date) -> Date {
        calendar.date(byAdding: .day, value: offsetDays, to: base)!
    }

    private func mailIndex(count: Int) -> [String: MailIndexEntry] {
        var index: [String: MailIndexEntry] = [:]
        for number in 0 ..< count {
            let id = "mail-\(number)"
            index[id] = MailIndexEntry(
                subject: "Письмо \(number)",
                sender: "Отправитель \(number) <sender\(number)@example.com>",
                received: 1_700_000_000 + Double(number),
                mailboxID: "mailbox-work",
                messageID: "message-\(number)",
                body: "Тело письма \(number)"
            )
        }
        return index
    }

    private func notesIndex(count: Int) -> [String: NotesIndexEntry] {
        var index: [String: NotesIndexEntry] = [:]
        for number in 0 ..< count {
            let id = "note-\(number)"
            index[id] = NotesIndexEntry(
                id: id,
                folderID: "folder-work",
                account: "iCloud",
                folderName: "Работа",
                title: "Заметка \(number)",
                created: 1_700_000_000 + Double(number),
                modified: 1_700_100_000 + Double(number),
                body: "Тело заметки \(number)",
                attachments: number % 3
            )
        }
        return index
    }

    private func calendarDay(_ day: Date) -> CalendarDay {
        CalendarDay(day: calendar.startOfDay(for: day), calendars: [], events: [])
    }

    private func calendarDays(from base: Date, count: Int) -> [Date: CalendarDay] {
        var days: [Date: CalendarDay] = [:]
        for offset in 0 ..< count {
            let day = calendar.startOfDay(for: moment(offset, from: base))
            days[day] = calendarDay(day)
        }
        return days
    }

    // MARK: - Кэш фактов на больших индексах

    @Test func factsReadStaysConstantWithTwoThousandEntries() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.mailIndexEntries = mailIndex(count: 2000)
        model.notesIndexEntries = notesIndex(count: 2000)

        #expect(model.analyticsFacts.mail.count == 2000)
        #expect(model.analyticsFacts.notes.count == 2000)
        let builds = model.analyticsFactsBuilds

        // Повторные чтения не пересобирают факты и не строят слепков индексов.
        for _ in 0 ..< 50 {
            _ = model.analyticsFacts
            _ = model.analyticsRecords(for: AnalyticsSourceID.mail)
            _ = model.analyticsRecords(for: AnalyticsSourceID.notes)
        }
        #expect(model.analyticsFactsBuilds == builds)

        // Изменение одной записи почты сбрасывает кэш.
        var mail = model.mailIndexEntries
        mail["mail-7"]?.subject = "Новая тема"
        model.mailIndexEntries = mail
        #expect(model.analyticsFacts.mail.first { $0.id == "mail-7" }?.value("subject") == .text("Новая тема"))
        #expect(model.analyticsFactsBuilds == builds + 1)

        // Изменение одной записи заметок тоже сбрасывает кэш.
        var notes = model.notesIndexEntries
        notes["note-9"]?.title = "Новое название"
        model.notesIndexEntries = notes
        #expect(model.analyticsFacts.notes.first { $0.id == "note-9" }?.value("title") == .text("Новое название"))
        #expect(model.analyticsFactsBuilds == builds + 2)

        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == builds + 2)
    }

    @Test func everySourceAssignmentInvalidatesFacts() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        _ = model.analyticsFacts
        var builds = model.analyticsFactsBuilds

        model.artifactsMap = ArtifactsMap(entries: [
            "artifact-1": ArtifactRecord(id: "artifact-1", title: "Документ", path: "/tmp/a"),
        ])
        #expect(model.analyticsFacts.artifacts.count == 1)
        #expect(model.analyticsFactsBuilds == builds + 1)
        builds = model.analyticsFactsBuilds

        model.taskFields = [TaskFieldDefinition(id: "F-1", title: "Поле", kind: .text)]
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == builds + 1)
        builds = model.analyticsFactsBuilds

        let today = Calendar.current.startOfDay(for: Date())
        model.calendarDays = [today: calendarDay(today)]
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == builds + 1)
        builds = model.analyticsFactsBuilds

        model.remindersSnapshot = RemindersListSnapshot(
            listIdentifier: "list-avedo",
            listTitle: "Avedo",
            calendarIdentifier: "cal-avedo",
            reminders: [AvedoReminder(identifier: "reminder-1", title: "Позвонить")]
        )
        #expect(model.analyticsFacts.reminders.count == 1)
        #expect(model.analyticsFactsBuilds == builds + 1)
        builds = model.analyticsFactsBuilds

        model.mailIndexEntries = ["mail-1": MailIndexEntry(
            subject: "Тема",
            sender: "Отправитель",
            received: 0,
            mailboxID: "mailbox",
            messageID: "message",
            body: ""
        )]
        #expect(model.analyticsFacts.mail.count == 1)
        #expect(model.analyticsFactsBuilds == builds + 1)
        builds = model.analyticsFactsBuilds

        model.notesIndexEntries = ["note-1": NotesIndexEntry(
            id: "note-1",
            folderID: "",
            account: "",
            folderName: "",
            title: "Заметка",
            created: 0,
            modified: 0,
            body: ""
        )]
        #expect(model.analyticsFacts.notes.count == 1)
        #expect(model.analyticsFactsBuilds == builds + 1)
    }

    // MARK: - Память прочитанных дней календаря

    @Test func calendarDayMemoryKeepsAllDaysUpToLimit() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let base = Calendar.current.startOfDay(for: Date())
        let limit = AvedoModel.calendarDayMemoryLimit
        #expect(limit == 366)

        model.calendarDays = systemDays(from: base, count: limit)
        #expect(model.calendarDays.count == limit)
        #expect(model.calendarDays[base] != nil)

        // Ровно граница: лишних дней нет, самый старый на месте.
        model.calendarDays = systemDays(from: base, count: limit)
        #expect(model.calendarDays.count == limit)
        #expect(model.calendarDays[base] != nil)
    }

    @Test func calendarDayMemoryEvictsOldestButKeepsTodayAndShownDay() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let system = Calendar.current
        let base = system.startOfDay(for: Date())
        let limit = AvedoModel.calendarDayMemoryLimit

        // 371 день: пять следующих за сегодняшним вытесняются, сегодня защищён.
        model.calendarDays = systemDays(from: base, count: limit + 5)
        #expect(model.calendarDays.count == limit)
        #expect(model.calendarDays[base] != nil)
        #expect(model.calendarDays[systemDay(1, from: base)] == nil)
        #expect(model.calendarDays[systemDay(5, from: base)] == nil)
        let newest = systemDay(limit + 4, from: base)
        #expect(model.calendarDays[newest] != nil)

        // Показанный в «Календаре» старый день не вытесняется: уходят следующие
        // по старшинству после него и сегодняшнего дня.
        let shown = systemDay(-400, from: base)
        model.showCalendar(day: shown)
        var days = systemDays(from: base, count: limit + 1)
        days[shown] = calendarDay(shown)
        model.calendarDays = days

        #expect(model.calendarDays[shown] != nil)
        #expect(model.calendarDays[base] != nil)
        #expect(model.calendarDays.count == limit)
        #expect(model.calendarDays[systemDay(1, from: base)] == nil)
        #expect(model.calendarDays[systemDay(2, from: base)] == nil)
        #expect(model.calendarDays[systemDay(3, from: base)] != nil)
    }

    @Test func pruningNeverDropsProtectedDayEvenWhenOlderThanWindow() {
        let system = Calendar.current
        let base = system.startOfDay(for: Date())
        let shown = systemDay(-400, from: base)
        var map = systemDays(from: base, count: 400)
        map[shown] = calendarDay(shown)

        let pruned = AvedoModel.prunedCalendarDays(
            map,
            limit: 366,
            keeping: [base, shown]
        )
        #expect(pruned.count == 366)
        #expect(pruned[shown] != nil)
        #expect(pruned[base] != nil)
        #expect(pruned[systemDay(1, from: base)] == nil)
    }

    private func systemDay(_ offset: Int, from base: Date) -> Date {
        let system = Calendar.current
        return system.startOfDay(for: system.date(byAdding: .day, value: offset, to: base)!)
    }

    private func systemDays(from base: Date, count: Int) -> [Date: CalendarDay] {
        var days: [Date: CalendarDay] = [:]
        for offset in 0 ..< count {
            let day = systemDay(offset, from: base)
            days[day] = calendarDay(day)
        }
        return days
    }

    // MARK: - Число строк в списке отчётов

    @Test func reportRowCountIsCachedUntilFactsOrReportChange() {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1),
            WorkCard(id: "T-2", title: "Вторая", column: .work, quadrant: 2),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let report = AnalyticsReport(
            id: "report-1",
            title: "Все задачи",
            source: AnalyticsSourceID.tasks,
            columns: ["title"]
        )

        #expect(model.analyticsRowCount(for: report) == 2)
        let builds = model.analyticsRowCountBuilds
        #expect(builds == 1)

        // Перерисовки списка берут сохранённое значение.
        for _ in 0 ..< 20 {
            #expect(model.analyticsRowCount(for: report) == 2)
        }
        #expect(model.analyticsRowCountBuilds == builds)

        // Изменение данных стола пересчитывает число строк.
        model.cards.append(WorkCard(id: "T-3", title: "Третья", column: .wait, quadrant: 3))
        #expect(model.analyticsRowCount(for: report) == 3)
        #expect(model.analyticsRowCountBuilds == builds + 1)

        // Изменение конфигурации отчёта пересчитывает значение.
        var filtered = report
        filtered.id = "report-2"
        filtered.filter = .and([
            AnalyticsCondition(field: "title", op: .equals, value: .text("Нет такой задачи")),
        ])
        #expect(model.analyticsRowCount(for: filtered) == 0)
        #expect(model.analyticsRowCountBuilds == builds + 2)

        // Повтор со старым отчётом берёт его собственное сохранённое значение.
        #expect(model.analyticsRowCount(for: report) == 3)
        #expect(model.analyticsRowCountBuilds == builds + 2)
    }

    @Test func reportRowCountCacheResetsOnDayChange() {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1)]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let report = AnalyticsReport(
            id: "report-1",
            title: "Все задачи",
            source: AnalyticsSourceID.tasks,
            columns: ["title"]
        )
        let day = calendar.startOfDay(for: Date())
        let nextDay = calendar.date(byAdding: .day, value: 1, to: day)!

        #expect(model.analyticsRowCount(for: report, calendar: calendar, now: day) == 1)
        let builds = model.analyticsRowCountBuilds

        // В пределах дня значение берётся из кэша.
        #expect(model.analyticsRowCount(for: report, calendar: calendar, now: day.addingTimeInterval(3600)) == 1)
        #expect(model.analyticsRowCountBuilds == builds)

        // Новый день сбрасывает значение: периоды в условиях зависят от даты.
        #expect(model.analyticsRowCount(for: report, calendar: calendar, now: nextDay) == 1)
        #expect(model.analyticsRowCountBuilds == builds + 1)
    }
}
