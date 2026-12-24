import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class LinksFakeMail: MailStoring {
    var available = true
    var mailboxes: [DeskMailbox] = []
    var letters: [DeskLetter] = []
    var bodies: [String: String] = [:]
    var hideLettersFromList = false
    private(set) var loadedMailboxes: [String?] = []
    private(set) var loadedLetterIDs: [String] = []

    var loads: Int { loadedMailboxes.count }
    var letterReads: Int { loadedLetterIDs.count }

    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void) {
        loadedMailboxes.append(mailboxID)
        guard available else {
            update(.failure(.automationDenied))
            return
        }
        let boxes = mailboxes.sorted { lhs, rhs in
            if lhs.inbox != rhs.inbox { return lhs.inbox }
            return lhs.name < rhs.name
        }
        let chosen = mailboxID.flatMap { id in boxes.first { $0.id == id } }
            ?? boxes.first { $0.inbox }
            ?? boxes.first
        let rows = hideLettersFromList
            ? []
            : letters.filter { $0.mailboxID == chosen?.id }.sorted { $0.received > $1.received }
        update(.picture(MailPicture(mailboxes: boxes, letters: rows, mailboxID: chosen?.id)))
    }

    func letter(_ id: String, update: @escaping @MainActor (DeskLetterBody?) -> Void) {
        loadedLetterIDs.append(id)
        guard available, let letter = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        update(DeskLetterBody(letter: letter, body: bodies[id] ?? ""))
    }

    func reply(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func replyAll(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func forward(_ id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func compose(update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func write(_ outgoing: DeskOutgoing, update: @escaping @MainActor (DeskOutgoing?) -> Void) { update(nil) }
    func send(id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void) { update(true) }
    func signatures(update: @escaping @MainActor ([DeskSignature]) -> Void) { update([]) }
}

@MainActor
struct MailLinksTests {
    private func inbox() -> DeskMailbox {
        DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "INBOX"),
            account: "iCloud",
            name: "INBOX",
            inbox: true
        )
    }

    private func archive() -> DeskMailbox {
        DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Archive"),
            account: "iCloud",
            name: "Archive",
            inbox: false
        )
    }

    private func makeLetter(
        box: DeskMailbox,
        messageID: String,
        subject: String = "Письмо",
        sender: String = "a@b.c",
        read: Bool = false,
        flagged: Bool = false,
        received: TimeInterval = 100,
        rfcID: String? = nil
    ) -> DeskLetter {
        DeskLetter(
            id: MailIdentity.letter(mailboxID: box.id, messageID: messageID),
            mailboxID: box.id,
            messageID: messageID,
            subject: subject,
            sender: sender,
            received: Date(timeIntervalSince1970: received),
            read: read,
            flagged: flagged,
            rfcID: rfcID
        )
    }

    private func temporaryIndexURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-mail-links-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("mail-index.json")
    }

    private func makeModel(
        cards: [WorkCard] = [],
        section: Section = .tasks
    ) -> (model: DeskModel, store: TestDeskStore) {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards
        snapshot.settings.place = Place(section: section, taskLayout: .board, cardID: nil)
        let store = TestDeskStore(snapshot)
        let model = DeskModel(snapshot: snapshot, store: store)
        model.mailSendDelay = 0
        model.mailIndexFileURL = temporaryIndexURL()
        return (model, store)
    }

    private func card(_ id: String = "T-1", letters: [TaskLetterLink] = [], mail: [TaskMail] = []) -> WorkCard {
        WorkCard(id: id, title: "Задача", column: .new, quadrant: 1, mail: mail, letters: letters)
    }

    // MARK: - Ссылка из письма

    @Test func letterLinkPrefersRFCAndKeepsRealMailbox() throws {
        let (model, _) = makeModel()
        let box = inbox()
        let withRFC = makeLetter(box: box, messageID: "1", subject: "  План\nна неделю ", rfcID: " <ABC@Mail.Example> ")

        let link = try #require(model.letterLink(for: withRFC))
        #expect(link.rfcID == "ABC@Mail.Example")
        #expect(link.linkKey == "rfc:ABC@Mail.Example")
        #expect(link.account == "iCloud")
        #expect(link.mailbox == "INBOX")
        #expect(link.appID == "1")
        #expect(link.subject == "План на неделю")

        let quiet = makeLetter(box: box, messageID: "2", subject: "Без номера")
        let quietLink = try #require(model.letterLink(for: quiet))
        #expect(quietLink.rfcID == nil)
        #expect(quietLink.linkKey == MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "2"))
        #expect(quietLink.linkKey == "app:iCloud|INBOX|2")
    }

    @Test func syntheticUnreadNeverEntersLink() throws {
        let (model, _) = makeModel()
        let realBox = inbox()
        // Письмо из сводной папки: id собран от синтетического ящика, но письмо помнит реальный ящик.
        let fromSmart = DeskLetter(
            id: MailIdentity.letter(mailboxID: MailIdentity.smartUnreadID, messageID: "10"),
            mailboxID: realBox.id,
            messageID: "10",
            subject: "Непрочитанное",
            sender: "a@b.c",
            received: Date(timeIntervalSince1970: 100),
            read: false,
            flagged: false
        )
        let link = try #require(model.letterLink(for: fromSmart))
        #expect(link.account == "iCloud")
        #expect(link.mailbox == "INBOX")
        #expect(link.account != MailIdentity.smartUnreadAccount)
        #expect(!link.linkKey.contains(MailIdentity.smartUnreadAccount))
        #expect(link.linkKey == MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "10"))

        // Нет ни реального ящика, ни записи в индексе — ссылка не создаётся.
        let lost = DeskLetter(
            id: MailIdentity.letter(mailboxID: MailIdentity.smartUnreadID, messageID: "11"),
            mailboxID: MailIdentity.smartUnreadID,
            messageID: "11",
            subject: "Потерянное",
            sender: "a@b.c",
            received: Date(timeIntervalSince1970: 100),
            read: false,
            flagged: false
        )
        #expect(model.letterLink(for: lost) == nil)

        // Запись индекса с реальным ящиком помогает восстановить ящик.
        model.mailIndexEntries[lost.id] = MailIndexEntry(
            subject: "Потерянное",
            sender: "a@b.c",
            received: 100,
            mailboxID: realBox.id,
            messageID: "11",
            body: "Текст"
        )
        let recovered = try #require(model.letterLink(for: lost))
        #expect(recovered.account == "iCloud")
        #expect(recovered.mailbox == "INBOX")

        // Явная ссылка с синтетическим аккаунтом не привязывается.
        let (bound, _) = makeModel(cards: [card()])
        let synthetic = TaskLetterLink(
            rfcID: "synthetic@host",
            account: MailIdentity.smartUnreadAccount,
            mailbox: MailIdentity.smartUnreadName,
            appID: "10",
            subject: "Тема"
        )
        #expect(bound.bindLetterLink("T-1", link: synthetic) == false)
        #expect(bound.cards[0].letters.isEmpty)
    }

    // MARK: - Привязка, дедуп, отвязка и сохранение

    @Test func bindDeduplicatesPersistsAndUnbindKeepsTask() throws {
        let (model, store) = makeModel(cards: [card(mail: [TaskMail(id: "D-4", title: "Договор")])])
        let letter = makeLetter(box: inbox(), messageID: "1", subject: "Договор", rfcID: "doc@host")
        let link = try #require(model.letterLink(for: letter))

        #expect(model.bindLetter("T-1", letter: letter))
        #expect(model.cards[0].letters.count == 1)
        #expect(model.cards[0].letters[0].linkKey == link.linkKey)
        #expect(model.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(store.snapshot.cards[0].letters.map(\.linkKey) == [link.linkKey])

        let savesAfterFirst = store.saves
        #expect(model.bindLetter("T-1", letter: letter))
        #expect(model.cards[0].letters.count == 1)
        #expect(store.saves == savesAfterFirst)

        #expect(!model.bindLetter("нет-такой", letter: letter))

        let reopened = DeskModel(snapshot: store.snapshot, store: store)
        reopened.mailIndexFileURL = temporaryIndexURL()
        #expect(reopened.cards[0].letters.map(\.linkKey) == [link.linkKey])
        #expect(reopened.cards[0].letters[0].subject == "Договор")
        #expect(reopened.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])

        model.unbindLetter("T-1", key: link.linkKey)
        #expect(model.cards[0].letters.isEmpty)
        #expect(model.card("T-1") != nil)
        #expect(model.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(store.snapshot.cards[0].letters.isEmpty)
    }

    @Test func bindLetterLinkTakesSubjectFromIndexWhenEmpty() throws {
        let (model, _) = makeModel(cards: [card()])
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "5", subject: "Акт сверки", rfcID: "act@host")
        model.recordMailBody(letter: letter, body: "Текст", persist: false)
        let link = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "5", subject: "   ")

        #expect(model.bindLetterLink("T-1", link: link))
        let stored = model.cards[0].letters[0]
        #expect(stored.subject == "Акт сверки")
        #expect(stored.linkKey == MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "5"))

        // Невалидная составная ссылка без appID не привязывается.
        let invalid = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "", subject: "Тема")
        #expect(model.bindLetterLink("T-1", link: invalid) == false)
        #expect(model.cards[0].letters.count == 1)
    }

    // MARK: - Задача из письма

    @Test func createTaskFromMailBuildsCardWithoutTouchingRates() throws {
        let (model, _) = makeModel()
        let letter = makeLetter(box: inbox(), messageID: "1", subject: "  Договор\nна подпись  ", rfcID: "deal@host")

        let id = try #require(model.createTask(fromMail: letter))
        let created = try #require(model.card(id))
        #expect(created.title == "Договор на подпись")
        #expect(created.column == .new)
        #expect(created.quadrant == 4)
        #expect(created.letters == [TaskLetterLink(
            rfcID: "deal@host",
            account: "iCloud",
            mailbox: "INBOX",
            appID: "1",
            subject: "Договор на подпись"
        )])
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .board)
        #expect(model.place.cardID == id)
        #expect(model.taskWindowID == id)
        #expect(model.hours.isEmpty)
        #expect(model.clientRate.isEmpty)
        #expect(model.internalRate.isEmpty)
    }

    @Test func createTaskFromMailRejectsEmptySubject() {
        let (model, _) = makeModel()
        let before = model.cards
        let empty = makeLetter(box: inbox(), messageID: "1", subject: "  \n  ")
        #expect(model.createTask(fromMail: empty) == nil)
        #expect(model.cards == before)
    }

    // MARK: - Связанные задачи и предикат

    @Test func linkedCardsIgnoreLegacyMail() throws {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "1", subject: "Договор", rfcID: "doc@host")
        let link = TaskLetterLink(rfcID: "doc@host", account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Договор")
        let legacyID = letter.id
        let (model, _) = makeModel(cards: [
            WorkCard(id: "T-1", title: "Новая", column: .new, quadrant: 1, letters: [link]),
            WorkCard(id: "T-2", title: "Legacy", column: .new, quadrant: 1, mail: [TaskMail(id: legacyID, title: "Договор")]),
        ])

        #expect(model.linkedCards(for: letter).map(\.id) == ["T-1"])
        #expect(model.linkedCards(for: link).map(\.id) == ["T-1"])
        #expect(model.linkedLetterKeys() == [link.linkKey])
        #expect(model.isLetterLinked(letter))
        #expect(model.isLetterLinked(link))

        let unlinked = makeLetter(box: box, messageID: "2", subject: "Другое")
        #expect(model.linkedCards(for: unlinked).isEmpty)
        #expect(!model.isLetterLinked(unlinked))
    }

    @Test func linkedCardsMatchCompositeLinkForLetterWithRFC() {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "1", subject: "Письмо", rfcID: "new@host")
        let composite = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Письмо")
        let (model, _) = makeModel(cards: [card(letters: [composite])])
        #expect(model.isLetterLinked(letter))
        #expect(model.linkedCards(for: letter).map(\.id) == ["T-1"])
    }

    // MARK: - Пикер по локальному индексу

    @Test func pickerLettersReadsOnlyIndexAndFilters() throws {
        let box = inbox()
        let first = makeLetter(box: box, messageID: "1", subject: "Акт сверки", sender: "buh@example.com", received: 100, rfcID: "act@host")
        let second = makeLetter(box: box, messageID: "2", subject: "Договор аренды", sender: "Босс <boss@example.com>", received: 200)
        let (model, _) = makeModel()
        let gate = LinksFakeMail()
        gate.mailboxes = [box]
        gate.letters = [first, second]
        model.use(gate)
        model.recordMailBody(letter: first, body: "тело", persist: false)
        model.recordMailBody(letter: second, body: "тело", persist: false)
        model.mailIndexEntries["битый-ключ"] = MailIndexEntry(
            subject: "Мусор",
            sender: "x@y.z",
            received: 999,
            mailboxID: box.id,
            messageID: "x",
            body: ""
        )

        let all = model.pickerLetters(query: "")
        #expect(gate.loads == 0)
        #expect(all.map(\.subject) == ["Договор аренды", "Акт сверки"])
        #expect(all[0].linkKey == MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "2"))
        #expect(all[1].linkKey == "rfc:act@host")
        #expect(all[1].account == "iCloud")
        #expect(all[1].mailbox == "INBOX")

        #expect(model.pickerLetters(query: "АКТ").map(\.subject) == ["Акт сверки"])
        #expect(model.pickerLetters(query: "boss@").map(\.subject) == ["Договор аренды"])
        #expect(model.pickerLetters(query: "не найдено").isEmpty)
        #expect(gate.loads == 0)
    }

    // MARK: - Поиск и фильтр linkedOnly

    @Test func mailFilterLinkedOnlyCombinesWithOtherFiltersAndResets() {
        let cal = Calendar.current
        let now = Date()
        let old = cal.date(byAdding: .day, value: -30, to: now) ?? now
        let box = inbox()
        func item(_ id: String, subject: String, sender: String, received: Date, read: Bool, flagged: Bool, rfc: String? = nil) -> DeskLetter {
            makeLetter(
                box: box,
                messageID: id,
                subject: subject,
                sender: sender,
                read: read,
                flagged: flagged,
                received: received.timeIntervalSince1970,
                rfcID: rfc
            )
        }
        let linkedUnread = item("1", subject: "План на неделю", sender: "boss@company.ru", received: now, read: false, flagged: true, rfc: "one@host")
        let linkedRead = item("2", subject: "Отчёт", sender: "Планёрка <plan@team.ru>", received: now, read: true, flagged: false, rfc: "two@host")
        let unlinked = item("3", subject: "План старое", sender: "archive@old.ru", received: old, read: false, flagged: true, rfc: "three@host")
        let letters = [linkedUnread, linkedRead, unlinked]
        let keys: Set<String> = ["rfc:one@host", "rfc:two@host"]

        #expect(MailFilter(linkedOnly: true).apply(to: letters, now: now, linkedKeys: keys).map(\.messageID) == ["1", "2"])
        #expect(MailFilter(unreadOnly: true, linkedOnly: true).apply(to: letters, now: now, linkedKeys: keys).map(\.messageID) == ["1"])
        #expect(MailFilter(flaggedOnly: true, linkedOnly: true).apply(to: letters, now: now, linkedKeys: keys).map(\.messageID) == ["1"])
        #expect(MailFilter(linkedOnly: true, period: .today).apply(to: letters, now: now, linkedKeys: keys).map(\.messageID) == ["1", "2"])
        #expect(MailFilter(query: "план", scope: .all, linkedOnly: true).apply(to: letters, now: now, linkedKeys: keys).map(\.messageID) == ["1", "2"])
        // Без ключей список пуст.
        #expect(MailFilter(linkedOnly: true).apply(to: letters, now: now).isEmpty)
        // Сочетание с композитным ключом по письму без RFC.
        let quiet = item("4", subject: "Без номера", sender: "a@b.c", received: now, read: false, flagged: false)
        let quietKey = MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "4")
        #expect(MailFilter(linkedOnly: true).apply(to: [quiet], now: now, linkedKeys: [quietKey]).map(\.messageID) == ["4"])

        #expect(MailFilter(linkedOnly: true).hasQuickFilter)
        #expect(MailFilter(linkedOnly: true).isActive)
        var reset = MailFilter(query: "x", unreadOnly: true, linkedOnly: true, period: .today)
        reset.reset()
        #expect(reset == MailFilter())
        #expect(reset.linkedOnly == false)
    }

    @Test func searchMailIndexFiltersLinkedOnlyWithoutBreakingCache() throws {
        let box = inbox()
        let first = makeLetter(box: box, messageID: "1", subject: "Акт сверки", sender: "buh@example.com", received: 100, rfcID: "act@host")
        let second = makeLetter(box: box, messageID: "2", subject: "Акт без связи", sender: "boss@example.com", received: 200)
        let (model, _) = makeModel(cards: [card(letters: [
            TaskLetterLink(rfcID: "act@host", account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Акт сверки"),
        ])])
        model.recordMailBody(letter: first, body: "подписанный акт", persist: false)
        model.recordMailBody(letter: second, body: "акт не нужен", persist: false)

        let version = model.mailIndexVersion
        let all = model.searchMailIndex(query: "акт", scope: .body)
        #expect(all.map(\.id) == [second.id, first.id])
        #expect(model.mailSearchCache.count == 1)
        #expect(model.mailSearchCacheOrder.last == MailSearchKey(needle: "акт", scope: .body, version: version))

        let linked = model.searchMailIndex(query: "акт", scope: .body, linkedOnly: true)
        #expect(linked.map(\.id) == [first.id])
        // Кэш по-прежнему хранит все совпадения и не зависит от фильтра связей.
        #expect(model.mailSearchCache.count == 1)
        #expect(model.mailSearchCache[MailSearchKey(needle: "акт", scope: .body, version: version)]?.count == 2)
        #expect(model.searchMailIndex(query: "акт", scope: .body).map(\.id) == [second.id, first.id])
        // Явный пустой набор ключей даёт пустой результат.
        #expect(model.searchMailIndex(query: "акт", scope: .body, linkedOnly: true, linkedKeys: []).isEmpty)
        // Композитный ключ тоже учитывается.
        let composite = MailLinkKey.composite(account: "iCloud", mailbox: "INBOX", appID: "2")
        #expect(model.searchMailIndex(query: "акт", scope: .body, linkedOnly: true, linkedKeys: [composite]).map(\.id) == [second.id])
    }

    // MARK: - Открытие письма из задачи

    @Test func openLetterFromTaskSwitchesSectionLoadsOnceAndOpensByRFC() throws {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "1", subject: "Договор", rfcID: "doc@host")
        let link = TaskLetterLink(rfcID: "doc@host", account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Договор")
        let (model, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [archive(), box]
        gate.letters = [letter]
        gate.bodies[letter.id] = "Текст договора"
        model.use(gate)

        // Открытие задачи почту не читает.
        model.open("T-1")
        #expect(model.place.section == .tasks)
        #expect(gate.loads == 0)
        #expect(gate.letterReads == 0)

        model.openLetterFromTask(link)
        #expect(model.place.section == .mail)
        #expect(model.mailMailboxID == box.id)
        #expect(gate.loadedMailboxes == [box.id])
        #expect(gate.letterReads == 1)
        #expect(gate.loadedLetterIDs == [letter.id])
        #expect(model.selectedLetterID == letter.id)
        #expect(model.letterBody?.body == "Текст договора")
        #expect(model.taskLetterNotice == nil)
        #expect(model.cards[0].letters == [link])
    }

    @Test func openLetterFromTaskOpensByCompositeKeyWhenNoRFC() throws {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "7", subject: "Без номера")
        let link = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "7", subject: "Без номера")
        let (model, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [box]
        gate.letters = [letter]
        gate.bodies[letter.id] = "Текст письма"
        model.use(gate)

        model.openLetterFromTask(link)
        #expect(model.place.section == .mail)
        #expect(gate.loads == 1)
        #expect(model.selectedLetterID == letter.id)
        #expect(model.letterBody?.body == "Текст письма")
        #expect(model.taskLetterNotice == nil)
    }

    @Test func openLetterFromTaskFallsBackToLocalIndex() throws {
        let box = inbox()
        let moved = archive()
        let letter = makeLetter(box: moved, messageID: "7", subject: "Перенесённое", rfcID: "moved@host")
        // Ссылка помнит старый ящик INBOX, а письмо в индексе уже в Archive.
        let link = TaskLetterLink(rfcID: "moved@host", account: "iCloud", mailbox: "INBOX", appID: "old-app-id", subject: "Перенесённое")
        let (model, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [box, moved]
        gate.letters = [letter]
        gate.bodies[letter.id] = "Текст перенесённого"
        gate.hideLettersFromList = true
        model.use(gate)
        model.mailIndexEntries[letter.id] = MailIndexEntry(
            subject: "Перенесённое",
            sender: "a@b.c",
            received: 100,
            mailboxID: moved.id,
            messageID: "7",
            body: "Текст перенесённого",
            rfcID: "moved@host"
        )

        model.openLetterFromTask(link)
        #expect(model.place.section == .mail)
        #expect(model.mailMailboxID == moved.id)
        #expect(gate.loadedMailboxes == [moved.id])
        #expect(model.selectedLetterID == letter.id)
        #expect(model.letterBody?.body == "Текст перенесённого")
        #expect(model.taskLetterNotice == nil)
    }

    @Test func openLetterFromTaskNotFoundKeepsLink() throws {
        let letter = makeLetter(box: inbox(), messageID: "1", subject: "Пропало")
        let link = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Пропало")
        let (model, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [inbox()]
        gate.letters = [letter]
        model.use(gate)

        // Ссылка на несуществующее письмо.
        let missing = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "999", subject: "Пропало")
        model.unbindLetter("T-1", key: link.linkKey)
        model.bindLetterLink("T-1", link: missing)
        model.openLetterFromTask(missing)
        #expect(model.taskLetterNotice == "Письмо не найдено")
        #expect(model.cards[0].letters.map(\.linkKey) == [missing.linkKey])
        #expect(model.place.section == .mail)
    }

    @Test func openLetterFromTaskWithoutStoreOrWithReadErrorKeepsLink() throws {
        let link = TaskLetterLink(rfcID: "doc@host", account: "iCloud", mailbox: "INBOX", appID: "1", subject: "Договор")

        let (noStore, _) = makeModel(cards: [card(letters: [link])])
        noStore.openLetterFromTask(link)
        #expect(noStore.taskLetterNotice == "Почта не подключена")
        #expect(noStore.cards[0].letters == [link])

        let (denied, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [inbox()]
        gate.available = false
        denied.use(gate)
        denied.openLetterFromTask(link)
        #expect(denied.taskLetterNotice == "Не удалось прочитать почту")
        #expect(denied.cards[0].letters == [link])
        #expect(gate.loads == 1)
    }

    @Test func openLetterFromTaskNeverSelectsSyntheticUnread() throws {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "1", subject: "Письмо", rfcID: "only@rfc")
        // Ссылка только с RFC-номером: ящик неизвестен, должен выбраться реальный ящик по умолчанию.
        let link = TaskLetterLink(rfcID: "only@rfc", subject: "Письмо")
        let (model, _) = makeModel(cards: [card(letters: [link])])
        let gate = LinksFakeMail()
        gate.mailboxes = [box, DeskMailbox(
            id: MailIdentity.smartUnreadID,
            account: MailIdentity.smartUnreadAccount,
            name: MailIdentity.smartUnreadName,
            inbox: false
        )]
        gate.letters = [letter]
        gate.bodies[letter.id] = "Текст"
        model.use(gate)

        model.openLetterFromTask(link)
        #expect(model.mailMailboxID == box.id)
        #expect(model.mailMailboxID != MailIdentity.smartUnreadID)
        #expect(gate.loadedMailboxes == [nil])
        #expect(model.selectedLetterID == letter.id)
        #expect(model.taskLetterNotice == nil)
    }

    // MARK: - Кэши связей и индексов

    @Test func linkedKeysAndCardsCacheFollowCardChanges() throws {
        let box = inbox()
        let letter = makeLetter(box: box, messageID: "1", subject: "Письмо", rfcID: "cache@host")
        let (model, _) = makeModel(cards: [card()])
        #expect(model.linkedLetterKeys().isEmpty)
        #expect(!model.isLetterLinked(letter))
        #expect(model.bindLetter("T-1", letter: letter))
        let link = try #require(model.letterLink(for: letter))
        #expect(model.linkedLetterKeys() == [link.linkKey])
        #expect(model.isLetterLinked(letter))
        #expect(model.isLetterLinked(link))
        #expect(model.linkedCards(for: letter).map(\.id) == ["T-1"])
        #expect(model.linkedCards(for: link).map(\.id) == ["T-1"])

        model.unbindLetter("T-1", key: link.linkKey)
        #expect(model.linkedLetterKeys().isEmpty)
        #expect(!model.isLetterLinked(letter))
        #expect(model.linkedCards(for: letter).isEmpty)
        #expect(model.linkedCards(for: link).isEmpty)
    }

    @Test func indexEntryUsesVersionedIndexAndPicksNewestDuplicate() throws {
        let box = inbox()
        let (model, _) = makeModel()
        let first = makeLetter(box: box, messageID: "1", subject: "Первый", received: 100, rfcID: "<dup@host>")
        let second = makeLetter(box: box, messageID: "2", subject: "Второй", received: 200, rfcID: "dup@host")
        model.recordMailBody(letter: first, body: "тело первого", persist: false)
        model.recordMailBody(letter: second, body: "тело второго", persist: false)

        let byRFC = TaskLetterLink(rfcID: "dup@host", subject: "")
        #expect(model.indexEntry(for: byRFC)?.body == "тело второго")
        #expect(model.indexEntry(for: byRFC)?.messageID == "2")
        let composite = TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "1", subject: "")
        #expect(model.indexEntry(for: composite)?.body == "тело первого")

        let newer = makeLetter(box: box, messageID: "1", subject: "Первый", received: 300, rfcID: "<dup@host>")
        model.recordMailBody(letter: newer, body: "тело первого", persist: false)
        #expect(model.indexEntry(for: byRFC)?.body == "тело первого")
        #expect(model.indexEntry(for: byRFC)?.messageID == "1")
        #expect(model.pickerLetters(query: "дуп").isEmpty)
    }

    @Test func pickerLettersUsesNormalizedSortedCacheAndUpdatesOnRecordChange() {
        let box = inbox()
        let (model, _) = makeModel()
        let first = makeLetter(box: box, messageID: "1", subject: "Альфа", sender: "A@Example.com", received: 100)
        let second = makeLetter(box: box, messageID: "2", subject: "Бета", sender: "B@Example.com", received: 200)
        model.recordMailBody(letter: first, body: "тело", persist: false)
        model.recordMailBody(letter: second, body: "тело", persist: false)

        #expect(model.pickerLetters(query: "").map(\.subject) == ["Бета", "Альфа"])
        #expect(model.pickerLetters(query: "  АЛЬФА ").map(\.subject) == ["Альфа"])
        #expect(model.pickerLetters(query: "b@example").map(\.subject) == ["Бета"])

        let updated = makeLetter(box: box, messageID: "2", subject: "Гамма", sender: "B@Example.com", received: 200)
        model.recordMailBody(letter: updated, body: "тело", persist: false)
        #expect(model.pickerLetters(query: "бета").isEmpty)
        #expect(model.pickerLetters(query: "гамма").map(\.subject) == ["Гамма"])
    }

    @Test func letterLinkRecoversMailboxFromIndexByRFC() throws {
        let box = inbox()
        let (model, _) = makeModel()
        let lost = DeskLetter(
            id: MailIdentity.letter(mailboxID: MailIdentity.smartUnreadID, messageID: "11"),
            mailboxID: MailIdentity.smartUnreadID,
            messageID: "11",
            subject: "Потерянное",
            sender: "a@b.c",
            received: Date(timeIntervalSince1970: 100),
            read: false,
            flagged: false,
            rfcID: "<move@host>"
        )
        let indexed = makeLetter(box: box, messageID: "99", subject: "Переехало", received: 200, rfcID: "move@host")
        model.recordMailBody(letter: indexed, body: "Текст", persist: false)

        let link = try #require(model.letterLink(for: lost))
        #expect(link.account == "iCloud")
        #expect(link.mailbox == "INBOX")
        #expect(link.appID == "11")
        #expect(link.linkKey == "rfc:move@host")
    }
}
