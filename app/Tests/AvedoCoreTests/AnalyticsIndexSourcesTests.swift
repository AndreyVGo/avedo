import Foundation
import Testing
@testable import AvedoCore

// MARK: - Счётчики хранилищ

/// Почта, которая только считает обращения. Если статистика начнёт читать
/// Mail.app или загружать письма ради фактов, счётчики это покажут.
@MainActor
private final class CountingMail: MailStoring {
    private(set) var loads = 0
    private(set) var letterReads = 0

    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void) {
        loads += 1
        update(.failure(.notRunning))
    }

    func letter(_ id: String, update: @escaping @MainActor (AvedoLetterBody?) -> Void) {
        letterReads += 1
        update(nil)
    }

    func reply(to id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void) { update(nil) }
    func replyAll(to id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void) { update(nil) }
    func forward(_ id: String, update: @escaping @MainActor (AvedoOutgoing?) -> Void) { update(nil) }
    func compose(update: @escaping @MainActor (AvedoOutgoing?) -> Void) { update(nil) }
    func write(_ outgoing: AvedoOutgoing, update: @escaping @MainActor (AvedoOutgoing?) -> Void) { update(nil) }
    func send(id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }

    func saveAttachment(
        letterID: String,
        index: Int,
        to path: String,
        update: @escaping @MainActor (Bool) -> Void
    ) {
        update(false)
    }

    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }

    func signatures(update: @escaping @MainActor ([AvedoSignature]) -> Void) { update([]) }
}

/// Заметки, которые только считают обращения к Apple Events.
@MainActor
private final class CountingNotes: NotesStoring {
    private(set) var loads = 0
    private(set) var reads = 0
    private(set) var creates = 0

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loads += 1
        update(nil)
    }

    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void) {
        reads += 1
        update(nil)
    }

    func create(
        title: String,
        html: String,
        folderID: String?,
        update: @escaping @MainActor (AvedoNoteSummary?) -> Void
    ) {
        creates += 1
        update(nil)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
}

struct AnalyticsIndexSourcesTests {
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

    private var workMailbox: String {
        MailIdentity.mailbox(account: "iCloud", name: "Входящие")
    }

    private var archiveMailbox: String {
        MailIdentity.mailbox(account: "Gmail", name: "Архив")
    }

    private func letterID(_ mailboxID: String, _ messageID: String) -> String {
        MailIdentity.letter(mailboxID: mailboxID, messageID: messageID)
    }

    private var invoiceID: String { letterID(workMailbox, "m-1") }
    private var meetingID: String { letterID(workMailbox, "m-2") }
    private var digestID: String { letterID(archiveMailbox, "m-3") }
    private var smartUnreadID: String { letterID(MailIdentity.smartUnreadID, "m-4") }

    private var mailIndex: [String: MailIndexEntry] {
        [
            invoiceID: MailIndexEntry(
                subject: " Счёт за декабрь ",
                sender: "Бухгалтер <buh@firm.ru>",
                received: moment(2026, 12, 1, 9).timeIntervalSince1970,
                mailboxID: workMailbox,
                messageID: "m-1",
                body: "Счёт во вложении.",
                read: false,
                flagged: false,
                attachmentCount: 2
            ),
            meetingID: MailIndexEntry(
                subject: "Планёрка",
                sender: "Коллеги <team@firm.ru>",
                received: moment(2026, 12, 20, 18).timeIntervalSince1970,
                mailboxID: workMailbox,
                messageID: "m-2",
                body: "Повестка.",
                read: true,
                flagged: true,
                attachmentCount: 0
            ),
            // Старая запись без флагов и вложений: значения неизвестны, а не ложны.
            digestID: MailIndexEntry(
                subject: "Рассылка",
                sender: "Новости <news@example.com>",
                received: moment(2026, 11, 15, 12).timeIntervalSince1970,
                mailboxID: archiveMailbox,
                messageID: "m-3",
                body: "Дайджест."
            ),
            // Сводная папка «Непрочитанные»: реального ящика нет, даты и текста нет.
            smartUnreadID: MailIndexEntry(
                subject: "   ",
                sender: " ",
                received: 0,
                mailboxID: MailIdentity.smartUnreadID,
                messageID: "m-4",
                body: ""
            ),
            // Запись с пустым ключом в факты не попадает.
            "   ": MailIndexEntry(
                subject: "Пустой ключ",
                sender: "Никто <none@example.com>",
                received: moment(2026, 12, 2).timeIntervalSince1970,
                mailboxID: workMailbox,
                messageID: "m-5",
                body: ""
            ),
        ]
    }

    private var planID: String { "n-1" }
    private var protocolID: String { "n-2" }
    private var shoppingID: String { "n-3" }
    private var bareID: String { "n-4" }

    private var notesIndex: [String: NotesIndexEntry] {
        [
            planID: NotesIndexEntry(
                id: planID,
                folderID: "f-work",
                account: "iCloud",
                folderName: "Работа",
                title: "План",
                created: moment(2026, 12, 1, 10).timeIntervalSince1970,
                modified: moment(2026, 12, 20, 10).timeIntervalSince1970,
                body: "План на месяц.",
                bodyDate: moment(2026, 12, 20, 10).timeIntervalSince1970,
                attachments: 2
            ),
            protocolID: NotesIndexEntry(
                id: protocolID,
                folderID: "f-work",
                account: "iCloud",
                folderName: "Работа",
                title: "Протокол",
                created: moment(2026, 11, 10, 16).timeIntervalSince1970,
                modified: moment(2026, 12, 21, 9).timeIntervalSince1970,
                protected: true,
                body: "Протокол встречи.",
                bodyDate: moment(2026, 12, 21, 9).timeIntervalSince1970,
                attachments: 0
            ),
            shoppingID: NotesIndexEntry(
                id: shoppingID,
                folderID: "f-personal",
                account: "Gmail",
                folderName: "Личное",
                title: "Список покупок",
                created: moment(2026, 10, 5, 8).timeIntervalSince1970,
                modified: moment(2026, 10, 6, 8).timeIntervalSince1970,
                body: "Молоко.",
                bodyDate: nil,
                attachments: nil
            ),
            // Старый индекс без папки, дат и тела: кроме id и защиты ничего нет.
            bareID: NotesIndexEntry(
                id: bareID,
                folderID: "",
                account: "",
                folderName: "",
                title: "  ",
                created: 0,
                modified: 0,
                body: ""
            ),
        ]
    }

    private var mailFields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.mail)
    }

    private var noteFields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.notes)
    }

    // MARK: - Почта

    @Test func mailFactsComeFromLocalIndex() {
        let records = AnalyticsFactsBuilder.mailRecords(mailIndex, calendar: calendar)
        // Новые письма идут первыми, запись с пустым ключом отброшена.
        #expect(records.map(\.id) == [meetingID, invoiceID, digestID, smartUnreadID])

        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        #expect(byID[invoiceID]?.value("subject") == .text("Счёт за декабрь"))
        #expect(byID[invoiceID]?.value("sender") == .text("Бухгалтер <buh@firm.ru>"))
        #expect(byID[invoiceID]?.value("received") == .date(date("2026-12-01")))
        #expect(byID[invoiceID]?.value("mailbox") == .reference(id: workMailbox, title: "Входящие"))
        #expect(byID[invoiceID]?.value("account") == .text("iCloud"))

        #expect(byID[digestID]?.value("mailbox") == .reference(id: archiveMailbox, title: "Архив"))
        #expect(byID[digestID]?.value("account") == .text("Gmail"))
        #expect(byID[digestID]?.value("received") == .date(date("2026-11-15")))

        // У сводной папки «Непрочитанные» нет реального ящика, даты и темы.
        #expect(byID[smartUnreadID]?.value("subject") == AnalyticsValue.none)
        #expect(byID[smartUnreadID]?.value("sender") == AnalyticsValue.none)
        #expect(byID[smartUnreadID]?.value("received") == AnalyticsValue.none)
        #expect(byID[smartUnreadID]?.value("mailbox") == AnalyticsValue.none)
        #expect(byID[smartUnreadID]?.value("account") == AnalyticsValue.none)

        #expect(byID[invoiceID]?.value("read") == .bool(false))
        #expect(byID[invoiceID]?.value("flagged") == .bool(false))
        #expect(byID[invoiceID]?.value("attachments") == .number(2))
        #expect(byID[meetingID]?.value("read") == .bool(true))
        #expect(byID[meetingID]?.value("flagged") == .bool(true))
        #expect(byID[meetingID]?.value("attachments") == .number(0))

        // У старой записи индекса флаги и вложения неизвестны, а не ложны.
        for field in ["read", "flagged", "attachments"] {
            #expect(byID[digestID]?.value(field) == AnalyticsValue.none)
        }
    }

    @Test func mailAggregationsCountByMailboxAndMonth() {
        let records = AnalyticsFactsBuilder.mailRecords(mailIndex, calendar: calendar)

        #expect(
            AnalyticsEngine.aggregate(records, measure: .count, field: nil, fields: mailFields)
                == .number(4)
        )
        #expect(
            AnalyticsEngine.aggregate(records, measure: .distinct, field: "mailbox", fields: mailFields)
                == .number(2)
        )

        let byMailbox = AnalyticsEngine.group(records, by: "mailbox", fields: mailFields, measure: .count)
        #expect(byMailbox.map(\.label) == ["Входящие", "Архив", "—"])
        #expect(byMailbox.map(\.count) == [2, 1, 1])

        let byAccount = AnalyticsEngine.group(records, by: "account", fields: mailFields, measure: .count)
        #expect(byAccount.map(\.label) == ["iCloud", "Gmail", "—"])
        #expect(byAccount.map(\.count) == [2, 1, 1])

        let byMonth = AnalyticsEngine.group(
            records,
            by: "received",
            fields: mailFields,
            granularity: .month,
            measure: .count
        )
        #expect(byMonth.map(\.label) == ["12.2026", "11.2026", "—"])
        #expect(byMonth.map(\.count) == [2, 1, 1])

        // Условия работают на обычных полях каталога.
        let fromFirm = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "sender", op: .contains, value: .text("firm"))]),
            fields: mailFields
        )
        #expect(fromFirm.map(\.id) == [meetingID, invoiceID])

        let december = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "received", op: .thisMonth, value: .none)]),
            fields: mailFields,
            calendar: calendar,
            now: moment(2026, 12, 24, 12)
        )
        #expect(december.map(\.id) == [meetingID, invoiceID])

        // Флаги и вложения — обычные поля: группировка и сумма без выдуманных нулей.
        let byRead = AnalyticsEngine.group(records, by: "read", fields: mailFields, measure: .count)
        #expect(byRead.map(\.key) == ["true", "false", ""])
        #expect(byRead.map(\.count) == [1, 1, 2])
        #expect(
            AnalyticsEngine.aggregate(records, measure: .sum, field: "attachments", fields: mailFields)
                == .number(2)
        )
        let withAttachments = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "attachments", op: .greaterThan, value: .number(0))]),
            fields: mailFields
        )
        #expect(withAttachments.map(\.id) == [invoiceID])

        let inWork = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "mailbox", op: .equals, value: .reference(id: workMailbox, title: "Входящие"))]),
            fields: mailFields
        )
        #expect(inWork.map(\.id) == [meetingID, invoiceID])
    }

    // MARK: - Заметки

    @Test func noteFactsComeFromLocalIndex() {
        let records = AnalyticsFactsBuilder.noteRecords(notesIndex, calendar: calendar)
        // Сначала недавно изменённые.
        #expect(records.map(\.id) == [protocolID, planID, shoppingID, bareID])

        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        #expect(byID[planID]?.value("title") == .text("План"))
        #expect(byID[planID]?.value("folder") == .reference(id: "f-work", title: "Работа"))
        #expect(byID[planID]?.value("account") == .text("iCloud"))
        #expect(byID[planID]?.value("created") == .date(date("2026-12-01")))
        #expect(byID[planID]?.value("modified") == .date(date("2026-12-20")))
        #expect(byID[planID]?.value("attachments") == .number(2))
        #expect(byID[planID]?.value("protected") == .bool(false))

        #expect(byID[protocolID]?.value("protected") == .bool(true))
        // Ноль вложений — известное значение, пустое — неизвестное.
        #expect(byID[protocolID]?.value("attachments") == .number(0))
        #expect(byID[shoppingID]?.value("attachments") == AnalyticsValue.none)
        #expect(byID[shoppingID]?.value("folder") == .reference(id: "f-personal", title: "Личное"))

        // Старая запись индекса: только id и защита.
        #expect(byID[bareID]?.value("title") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("folder") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("account") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("created") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("modified") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("attachments") == AnalyticsValue.none)
        #expect(byID[bareID]?.value("protected") == .bool(false))

        // Тело заметки в каталог не попадает.
        #expect(byID[planID]?.value("body") == AnalyticsValue.none)
    }

    @Test func noteAggregationsByFolderAttachmentsAndMonth() {
        let records = AnalyticsFactsBuilder.noteRecords(notesIndex, calendar: calendar)

        #expect(
            AnalyticsEngine.aggregate(records, measure: .count, field: nil, fields: noteFields)
                == .number(4)
        )
        #expect(
            AnalyticsEngine.aggregate(records, measure: .sum, field: "attachments", fields: noteFields)
                == .number(2)
        )

        let withAttachments = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "attachments", op: .greaterThan, value: .number(0))]),
            fields: noteFields
        )
        #expect(withAttachments.map(\.id) == [planID])

        let byFolder = AnalyticsEngine.group(records, by: "folder", fields: noteFields, measure: .count)
        #expect(byFolder.map(\.label) == ["Работа", "Личное", "—"])
        #expect(byFolder.map(\.count) == [2, 1, 1])

        let attachmentsByFolder = AnalyticsEngine.group(
            records,
            by: "folder",
            fields: noteFields,
            measure: .sum,
            measureField: "attachments"
        )
        let work = attachmentsByFolder.first { $0.key == "f-work" }
        let personal = attachmentsByFolder.first { $0.key == "f-personal" }
        #expect(work?.measure == .number(2))
        #expect(personal?.measure == AnalyticsValue.none)

        let byMonth = AnalyticsEngine.group(
            records,
            by: "created",
            fields: noteFields,
            granularity: .month,
            measure: .count
        )
        #expect(byMonth.map(\.label) == ["11.2026", "12.2026", "10.2026", "—"])
        #expect(byMonth.map(\.count) == [1, 1, 1, 1])

        let protected = AnalyticsEngine.group(records, by: "protected", fields: noteFields, measure: .share)
        #expect(protected.map(\.key) == ["true", "false"])
        #expect(protected.map(\.measure) == [.number(0.25), .number(0.75)])
    }

    // MARK: - Пустые индексы

    @Test func emptyIndexesGiveEmptyFacts() {
        #expect(AnalyticsFactsBuilder.mailRecords([:], calendar: calendar).isEmpty)
        #expect(AnalyticsFactsBuilder.noteRecords([:], calendar: calendar).isEmpty)

        let facts = AnalyticsFacts.empty
        #expect(facts.sourceIDs.contains(AnalyticsSourceID.mail))
        #expect(facts.sourceIDs.contains(AnalyticsSourceID.notes))
        for source in [AnalyticsSourceID.mail, AnalyticsSourceID.notes] {
            #expect(facts.records(for: source)?.isEmpty == true)
            let report = AnalyticsReport(id: "r", title: "Пусто", source: source, columns: ["id"])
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

    @Test @MainActor func buildingFactsDoesNotLoadMailOrNotes() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let mail = CountingMail()
        let notes = CountingNotes()
        model.use(mail)
        model.use(notes)

        #expect(model.analyticsSources.map(\.id).contains(AnalyticsSourceID.mail))
        #expect(model.analyticsSources.map(\.id).contains(AnalyticsSourceID.notes))

        // Пустые индексы: пустые наборы и ни одного обращения к хранилищам.
        #expect(model.analyticsFacts.mail.isEmpty)
        #expect(model.analyticsFacts.notes.isEmpty)

        // Индексы уже в памяти — как после явной индексации.
        model.mailIndexEntries = mailIndex
        model.notesIndexEntries = notesIndex

        #expect(model.analyticsFacts.mail.count == 4)
        #expect(model.analyticsFacts.notes.count == 4)
        #expect(model.analyticsRecords(for: AnalyticsSourceID.mail).count == 4)
        #expect(model.analyticsRecords(for: AnalyticsSourceID.notes).count == 4)

        for source in [AnalyticsSourceID.mail, AnalyticsSourceID.notes] {
            let table = model.analyticsTable(
                for: AnalyticsReport(id: "r", title: "Всё", source: source, columns: ["id"])
            )
            #expect(table.rows.count == 4)
            #expect(table.issues.isEmpty)
        }

        let byMonth = model.analyticsTable(
            for: AnalyticsReport(
                id: "r2",
                title: "Письма по месяцам",
                source: AnalyticsSourceID.mail,
                columns: ["subject", "mailbox", "received"],
                sort: [AnalyticsSort(field: "received", direction: .descending)]
            ),
            calendar: calendar
        )
        #expect(byMonth.rows.map(\.recordID) == [meetingID, invoiceID, digestID, smartUnreadID])

        #expect(mail.loads == 0)
        #expect(mail.letterReads == 0)
        #expect(notes.loads == 0)
        #expect(notes.reads == 0)
        #expect(notes.creates == 0)
    }

    // MARK: - Кэш по токенам индексов

    @Test @MainActor func modelCachesIndexFactsByVersionTokens() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        #expect(model.analyticsFacts.mail.isEmpty)
        #expect(model.analyticsFacts.notes.isEmpty)
        let builds = model.analyticsFactsBuilds

        model.mailIndexEntries = mailIndex
        #expect(model.analyticsFacts.mail.count == 4)
        #expect(model.analyticsFactsBuilds == builds + 1)

        // Повторное чтение без изменений кэш не пересобирает.
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == builds + 1)

        // Любое присвоение индекса меняет токен: пересборка гарантирована,
        // даже если изменилось только тело письма.
        var entries = model.mailIndexEntries
        entries[invoiceID]?.body = "Другое тело."
        model.mailIndexEntries = entries
        #expect(model.analyticsFacts.mail.count == 4)
        #expect(model.analyticsFactsBuilds == builds + 2)

        // Изменилась тема: факты пересобираются и содержат новое значение.
        entries[invoiceID]?.subject = "Счёт за январь"
        model.mailIndexEntries = entries
        #expect(model.analyticsFacts.mail.first { $0.id == invoiceID }?.value("subject") == .text("Счёт за январь"))
        #expect(model.analyticsFactsBuilds == builds + 3)

        model.notesIndexEntries = notesIndex
        #expect(model.analyticsFacts.notes.count == 4)
        #expect(model.analyticsFactsBuilds == builds + 4)

        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == builds + 4)
    }
}
