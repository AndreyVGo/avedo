import Combine
import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class FakeMail: MailStoring {
    enum Access {
        case full
        case denied
        case asking
    }

    var access: Access = .denied
    var mailboxes: [DeskMailbox] = []
    var letters: [DeskLetter] = []
    var bodies: [String: String] = [:]
    var outgoings: [DeskOutgoing] = []
    private(set) var reads = 0
    private(set) var sends = 0
    var savedAttachments: [(letterID: String, index: Int, path: String)] = []
    var attachedFiles: [(outgoingID: String, path: String)] = []
    var signaturesList: [DeskSignature] = []

    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void) {
        guard access == .full else {
            update(.failure(access == .asking ? .consentRequired : .automationDenied))
            return
        }
        reads += 1
        let boxes = mailboxes.sorted { lhs, rhs in
            if lhs.inbox != rhs.inbox { return lhs.inbox }
            return lhs.name < rhs.name
        }
        let chosen = mailboxID.flatMap { id in boxes.first { $0.id == id } }
            ?? boxes.first { $0.inbox }
            ?? boxes.first
        let rows = letters
            .filter { $0.mailboxID == chosen?.id }
            .sorted { $0.received > $1.received }
        update(.picture(MailPicture(mailboxes: boxes, letters: rows, mailboxID: chosen?.id)))
    }

    func letter(_ id: String, update: @escaping @MainActor (DeskLetterBody?) -> Void) {
        guard access == .full, let letter = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        reads += 1
        update(DeskLetterBody(letter: letter, body: bodies[id] ?? ""))
    }

    func reply(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard access == .full, let letter = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        let subject = letter.subject.hasPrefix("Re:") ? letter.subject : "Re: \(letter.subject)"
        let outgoing = DeskOutgoing(id: "out-\(outgoings.count + 1)", subject: subject, body: bodies[id] ?? "")
        outgoings.append(outgoing)
        update(outgoing)
    }

    func compose(update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard access == .full else {
            update(nil)
            return
        }
        let outgoing = DeskOutgoing(id: "out-\(outgoings.count + 1)", subject: "", body: "")
        outgoings.append(outgoing)
        update(outgoing)
    }

    func write(_ outgoing: DeskOutgoing, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard access == .full, let index = outgoings.firstIndex(where: { $0.id == outgoing.id }) else {
            update(nil)
            return
        }
        outgoings[index] = outgoing
        update(outgoing)
    }

    func send(id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, let index = outgoings.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        outgoings.remove(at: index)
        sends += 1
        update(true)
    }

    func replyAll(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard access == .full, let letter = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        let outgoing = DeskOutgoing(
            id: "out-\(outgoings.count + 1)",
            subject: "Re: \(letter.subject)",
            body: bodies[id] ?? "",
            to: letter.sender
        )
        outgoings.append(outgoing)
        update(outgoing)
    }

    func forward(_ id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard access == .full, let letter = letters.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        let outgoing = DeskOutgoing(
            id: "out-\(outgoings.count + 1)",
            subject: "Fwd: \(letter.subject)",
            body: bodies[id] ?? ""
        )
        outgoings.append(outgoing)
        update(outgoing)
    }

    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, let index = letters.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        letters[index].read = read
        update(true)
    }

    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, let index = letters.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        letters[index].flagged = flagged
        update(true)
    }

    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, let at = letters.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        letters[at].flagged = index >= 0
        letters[at].flagIndex = index
        update(true)
    }

    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, letters.contains(where: { $0.id == id }) else {
            update(false)
            return
        }
        letters.removeAll { $0.id == id }
        update(true)
    }

    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, let index = letters.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        letters[index].mailboxID = mailboxID
        update(true)
    }

    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void) {
        guard access == .full, mailboxes.contains(where: { $0.id == mailboxID }) else {
            update(false)
            return
        }
        for index in letters.indices where letters[index].mailboxID == mailboxID {
            letters[index].read = true
        }
        update(true)
    }

    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void) {
        savedAttachments.append((letterID, index, path))
        update(access == .full)
    }

    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void) {
        attachedFiles.append((outgoingID, path))
        update(access == .full)
    }

    func signatures(update: @escaping @MainActor ([DeskSignature]) -> Void) {
        update(access == .full ? signaturesList : [])
    }
}

@MainActor
struct MailTests {



    private func openMail(
        mailboxes: [DeskMailbox] = [],
        letters: [DeskLetter] = [],
        access: FakeMail.Access = .full,
        section: Section = .mail,
        indexFile: URL? = nil
    ) -> (model: DeskModel, gate: FakeMail) {
        let model = DeskModel.sample()
        model.mailIndexFileURL = indexFile ?? testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let gate = FakeMail()
        gate.access = access
        gate.mailboxes = mailboxes
        gate.letters = letters
        model.use(gate)
        model.show(section: section)
        return (model, gate)
    }



    @Test func otherSectionDoesNotTouchMail() {
        let (model, gate) = openMail(mailboxes: [testInbox()], section: .today)
        #expect(gate.reads == 0)
        #expect(gate.sends == 0)
        #expect(model.mailLink == .notConnected)
    }

    @Test func missingAccessShowsDisconnectedAndDoesNotReadOrSend() {
        let (model, gate) = openMail(mailboxes: [testInbox()], letters: [testLetter(box: testInbox(), messageID: "1", subject: "План")], access: .denied)
        #expect(model.mailLink == .notConnected)
        #expect(gate.reads == 0)
        #expect(gate.sends == 0)
        model.replyToLetter(gate.letters[0].id)
        model.composeLetter()
        model.sendOutgoing(subject: "Новое", body: "Текст")
        #expect(gate.reads == 0)
        #expect(gate.sends == 0)
        #expect(gate.outgoings.isEmpty)
        #expect(model.outgoing == nil)
    }

    @Test func askingDoesNotReadUntilAccessIsFull() {
        let (model, gate) = openMail(access: .asking)
        #expect(gate.reads == 0)
        #expect(model.mailLink == .notConnected)
        gate.access = .full
        gate.mailboxes = [testInbox()]
        model.loadMail()
        #expect(gate.reads == 1)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.mailboxes.map(\.name) == ["INBOX"])
        #expect(picture.letters.isEmpty)
    }

    @Test func openMailboxShowsTheSameBoxesAndLetters() {
        let box = testInbox()
        let (model, gate) = openMail(mailboxes: [testArchive(), box], letters: [testLetter(box: box, messageID: "1", subject: "План")])
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.mailboxes.map(\.name) == ["INBOX", "Archive"])
        #expect(picture.letters.map(\.subject) == ["План"])
        #expect(gate.reads == 1)
    }

    @Test func emptyMailboxDoesNotInventALetter() {
        let (model, _) = openMail(mailboxes: [testInbox()])
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.isEmpty)
    }

    @Test func rereadShowsArrivalFlagAndDeletion() {
        let box = testInbox()
        let (model, gate) = openMail(mailboxes: [box], letters: [testLetter(box: box, messageID: "1", subject: "План")])
        gate.letters[0].flagged = true
        gate.letters.append(testLetter(box: box, messageID: "2", subject: "Новое"))
        model.loadMail(force: true)
        guard case .connected(let flagged) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(flagged.letters.map(\.subject) == ["Новое", "План"])
        #expect(flagged.letters.first { $0.subject == "План" }?.flagged == true)
        gate.letters.removeAll { $0.subject == "План" }
        model.loadMail(force: true)
        guard case .connected(let left) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(left.letters.map(\.subject) == ["Новое"])
    }

    @Test func openingALetterKeepsTheBodyOutOfTheDeskSnapshot() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Текст письма"
        let before = model.snapshot
        model.openLetter(item.id)
        #expect(model.letterBody?.body == "Текст письма")
        #expect(model.letterBody?.letter.subject == "План")
        #expect(model.snapshot == before)
        #expect(model.cards == before.cards)
    }

    @Test func reopeningALetterComesFromCache() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Текст письма"

        model.openLetter(item.id)
        let readsAfterFirst = gate.reads
        #expect(model.letterBody?.body == "Текст письма")
        #expect(model.mailLetterLoading == false)

        model.openLetter(item.id)
        #expect(gate.reads == readsAfterFirst)
        #expect(model.letterBody?.body == "Текст письма")
    }

    @Test func replyAndComposeCreateTheSameOutgoingWithoutWritingTheDesk() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Текст письма"
        let before = model.snapshot
        model.replyToLetter(item.id)
        #expect(gate.outgoings.map(\.subject) == ["Re: План"])
        model.setOutgoing(subject: "Ответ", body: "Коротко")
        #expect(gate.outgoings.map(\.subject) == ["Ответ"])
        #expect(gate.outgoings.map(\.body) == ["Коротко"])
        #expect(model.snapshot == before)
        model.composeLetter()
        #expect(gate.outgoings.count == 2)
        model.sendOutgoing(subject: "Новое", body: "Текст")
        #expect(gate.sends == 1)
        #expect(gate.outgoings.map(\.subject) == ["Ответ"])
        #expect(model.snapshot == before)
    }

    @Test func deniedReplyDoesNotCreateOrSend() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.access = .denied
        model.replyToLetter(item.id)
        model.composeLetter()
        model.sendOutgoing(subject: "Новое", body: "Текст")
        #expect(gate.outgoings.isEmpty)
        #expect(gate.sends == 0)
        #expect(model.outgoing == nil)
    }

    @Test func exchangeDropsDeletedLettersAndRejectsGarbage() {
        let json = """
        {"mailboxes":[{"account":"iCloud","name":"Archive","inbox":false},{"account":"iCloud","name":"INBOX","inbox":true}],"mailbox":{"account":"iCloud","name":"INBOX","inbox":true},"letters":[{"id":2,"subject":"Живое","sender":"a@b.c","received":20,"read":true,"flagged":true,"deleted":false},{"id":1,"subject":"Удалено","sender":"a@b.c","received":30,"read":true,"flagged":false,"deleted":true}]}
        """
        let picture = MailExchange.picture(from: json)
        #expect(picture?.mailboxes.map(\.name) == ["INBOX", "Archive"])
        #expect(picture?.letters.map(\.subject) == ["Живое"])
        #expect(picture?.letters.first?.flagged == true)
        #expect(MailExchange.picture(from: "нет") == nil)
        #expect(MailExchange.picture(from: "") == nil)
    }

    @Test func exchangeReadsOneLetterAndAnOutgoing() {
        let mailboxID = MailIdentity.mailbox(account: "iCloud", name: "INBOX")
        let json = """
        {"id":7,"subject":"Тема","sender":"a@b.c","received":10,"read":false,"flagged":false,"body":"Текст"}
        """
        let letter = MailExchange.letter(from: json, mailboxID: mailboxID)
        #expect(letter?.body == "Текст")
        #expect(letter?.letter.subject == "Тема")
        #expect(letter?.letter.messageID == "7")
        let outgoing = MailExchange.outgoing(from: #"{"id":"15","subject":"Re: Тема","body":"Ответ"}"#)
        #expect(outgoing == DeskOutgoing(id: "15", subject: "Re: Тема", body: "Ответ"))
        #expect(MailExchange.outgoing(from: #"{"id":"","subject":"","body":""}"#) == nil)
        #expect(MailExchange.letter(from: #"{"id":7,"subject":"Тема","sender":"a","received":1,"read":true,"flagged":false,"deleted":true,"body":"Текст"}"#, mailboxID: mailboxID) == nil)
    }

    @Test func emptyMailboxJsonDoesNotInventALetter() {
        let json = """
        {"mailboxes":[{"account":"","name":"INBOX","inbox":true}],"mailbox":{"account":"","name":"INBOX","inbox":true},"letters":[]}
        """
        let picture = MailExchange.picture(from: json)
        #expect(picture?.letters.isEmpty == true)
        #expect(picture?.mailboxID?.isEmpty == false)
    }

    @Test func letterActionsChangeReadFlagAndDelete() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Текст письма"
        model.openLetter(item.id)
        #expect(gate.letters[0].read == true)
        #expect(model.letterBody?.letter.read == true)

        model.toggleRead(item.id)
        #expect(gate.letters[0].read == false)
        #expect(model.letterBody?.letter.read == false)
        model.toggleFlag(item.id)
        #expect(gate.letters[0].flagged == true)
        model.deleteLetter(item.id)
        #expect(gate.letters.isEmpty)
        #expect(model.selectedLetterID == nil)
        #expect(model.letterBody == nil)
        #expect(model.mailNote == nil)
    }

    @Test func failedLetterActionLeavesNoteAndList() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])

        gate.access = .denied
        model.toggleRead(item.id)
        #expect(gate.letters[0].read == false)
        #expect(model.mailNote != nil)
    }

    @Test func moveLetterLeavesCurrentMailbox() throws {
        let box = testInbox()
        let target = testArchive()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [target, box], letters: [item])

        model.moveLetter(item.id, to: target.id)
        #expect(gate.letters.first?.mailboxID == target.id)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.isEmpty)
    }

    @Test func replyAllAndForwardOpenOutgoingWithRecipients() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Текст"

        model.replyAllToLetter(item.id)
        #expect(model.outgoing?.subject == "Re: План")
        #expect(model.outgoing?.to == "a@b.c")
        model.forwardLetter(item.id)
        #expect(model.outgoing?.subject == "Fwd: План")
    }

    @Test func composeWritesRecipientsAndSends() throws {
        let (model, gate) = openMail(mailboxes: [testInbox()])

        model.composeLetter()
        model.setOutgoing(subject: "Тема", body: "Текст", to: "one@example.com", cc: "two@example.com", bcc: "three@example.com")
        #expect(gate.outgoings.first?.to == "one@example.com")
        #expect(gate.outgoings.first?.cc == "two@example.com")
        #expect(gate.outgoings.first?.bcc == "three@example.com")
        model.sendOutgoing(subject: "Тема", body: "Текст", to: "four@example.com", cc: "", bcc: "")
        #expect(gate.sends == 1)
        #expect(gate.outgoings.isEmpty)
    }

    @Test func exchangeParsesUnreadAndRecipients() throws {
        let json = """
        {"mailboxes":[{"account":"iCloud","name":"INBOX","inbox":true,"unread":7}],"mailbox":{"account":"iCloud","name":"INBOX","inbox":true,"unread":7},"letters":[]}
        """
        let picture = MailExchange.picture(from: json)
        #expect(picture?.mailboxes.first?.unread == 7)
        let outgoing = MailExchange.outgoing(from: #"{"id":"15","subject":"Re: Тема","body":"Ответ","to":"a@b.c","cc":"d@e.f","bcc":""}"#)
        #expect(outgoing?.to == "a@b.c")
        #expect(outgoing?.cc == "d@e.f")
        #expect(outgoing?.bcc == "")
        #expect(outgoing?.kind == "compose")
        let forwarded = MailExchange.outgoing(from: #"{"id":"16","subject":"Fwd: Тема","body":"","kind":"forward"}"#)
        #expect(forwarded?.isForward == true)
    }

    @Test func exchangeReadsAttachments() {
        let mailboxID = MailIdentity.mailbox(account: "iCloud", name: "INBOX")
        let json = """
        {"id":7,"subject":"Тема","sender":"a@b.c","received":10,"read":false,"flagged":false,"body":"Текст","attachments":[{"name":"Акт.pdf","mime":"application/pdf","size":2048,"downloaded":true},{"name":"","mime":"text/plain","size":12,"downloaded":false}]}
        """
        let body = MailExchange.letter(from: json, mailboxID: mailboxID)
        #expect(body?.attachments.count == 2)
        #expect(body?.attachments.first?.name == "Акт.pdf")
        #expect(body?.attachments.first?.size == 2048)
        #expect(body?.attachments.first?.downloaded == true)
        #expect(body?.attachments.last?.name == "Вложение 2")
        #expect(body?.attachmentsKnown == true)
        let empty = MailExchange.letter(from: #"{"id":7,"subject":"Тема","sender":"a","received":1,"read":true,"flagged":false,"body":"Текст","attachments":[]}"#, mailboxID: mailboxID)
        #expect(empty?.attachments.isEmpty == true)
        #expect(empty?.attachmentsKnown == true)
        let withoutKey = MailExchange.letter(from: #"{"id":7,"subject":"Тема","sender":"a","received":1,"read":true,"flagged":false,"body":"Текст"}"#, mailboxID: mailboxID)
        #expect(withoutKey?.attachmentsKnown == false)
    }

    @Test func accountsAndMailboxesReorderAndCollapse() throws {
        let beta = DeskMailbox(
            id: MailIdentity.mailbox(account: "Beta", name: "INBOX"),
            account: "Beta",
            name: "INBOX",
            inbox: true
        )
        let alphaNotes = DeskMailbox(
            id: MailIdentity.mailbox(account: "Alpha", name: "Notes"),
            account: "Alpha",
            name: "Notes",
            inbox: false
        )
        let box = testInbox()
        let notes = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Notes"),
            account: "iCloud",
            name: "Notes",
            inbox: false
        )
        let (model, _) = openMail(mailboxes: [beta, alphaNotes, box, testArchive(), notes])
        model.mailAccountOrder = []
        model.mailMailboxOrder = []
        model.mailCollapsedAccounts = []

        let accounts = model.orderedMailAccounts()
        #expect(accounts.contains("Beta"))
        model.moveMailAccount("Beta", before: "iCloud")
        #expect(model.orderedMailAccounts().first == "Beta")

        let folders = model.orderedMailboxes(account: "iCloud")
        #expect(folders.map(\.name) == ["INBOX", "Archive", "Notes"])
        model.moveMailbox(notes.id, before: box.id)
        #expect(model.orderedMailboxes(account: "iCloud").map(\.name) == ["Notes", "INBOX", "Archive"])

        #expect(!model.isMailAccountCollapsed("Beta"))
        model.toggleMailAccountCollapsed("Beta")
        #expect(model.isMailAccountCollapsed("Beta"))
        model.toggleMailAccountCollapsed("Beta")
        #expect(!model.isMailAccountCollapsed("Beta"))

        model.mailFavoriteMailboxes = []
        model.toggleFavoriteMailbox(notes.id)
        #expect(model.isFavoriteMailbox(notes.id))
        #expect(model.favoriteMailboxes().map(\.id) == [notes.id])
        model.toggleFavoriteMailbox(notes.id)
        #expect(model.favoriteMailboxes().isEmpty)
    }

    @Test func quickFilterCoversUnreadFlaggedPeriodAndSearchScope() {
        let cal = Calendar.current
        let now = Date()
        let threeDaysAgo = cal.date(byAdding: .day, value: -3, to: now) ?? now
        let old = cal.date(byAdding: .day, value: -30, to: now) ?? now
        let box = testInbox()
        func item(_ id: String, subject: String, sender: String, received: Date, read: Bool, flagged: Bool) -> DeskLetter {
            testLetter(
                box: box,
                messageID: id,
                subject: subject,
                sender: sender,
                read: read,
                flagged: flagged,
                received: received.timeIntervalSince1970
            )
        }
        let letters = [
            item("1", subject: "План на неделю", sender: "boss@company.ru", received: now, read: false, flagged: true),
            item("2", subject: "Отчёт", sender: "Планёрка <plan@team.ru>", received: threeDaysAgo, read: true, flagged: false),
            item("3", subject: "Старое письмо", sender: "archive@old.ru", received: old, read: true, flagged: false),
        ]
        #expect(MailFilter(unreadOnly: true).apply(to: letters, now: now).map(\.messageID) == ["1"])
        #expect(MailFilter(flaggedOnly: true).apply(to: letters, now: now).map(\.messageID) == ["1"])
        #expect(MailFilter(period: .today).apply(to: letters, now: now).map(\.messageID) == ["1"])
        #expect(MailFilter(period: .week).apply(to: letters, now: now).map(\.messageID) == ["1", "2"])
        #expect(MailFilter(query: "план", scope: .all).apply(to: letters, now: now).map(\.messageID) == ["1", "2"])
        #expect(MailFilter(query: "план", scope: .subject).apply(to: letters, now: now).map(\.messageID) == ["1"])
        #expect(MailFilter(query: "план", scope: .sender).apply(to: letters, now: now).map(\.messageID) == ["2"])
        #expect(MailFilter(unreadOnly: true, period: .week).apply(to: letters, now: now).map(\.messageID) == ["1"])
        #expect(MailFilter().isActive == false)
        #expect(MailFilter(sort: .oldest).apply(to: letters, now: now).map(\.messageID) == ["3", "2", "1"])
        #expect(MailFilter(sort: .subject).apply(to: letters, now: now).map(\.messageID) == ["2", "1", "3"])
        #expect(MailFilter(sort: .sender).apply(to: letters, now: now).map(\.messageID) == ["3", "1", "2"])
        #expect(MailFilter(unreadOnly: true).hasQuickFilter == true)
        var reset = MailFilter(query: "x", unreadOnly: true, period: .today)
        reset.reset()
        #expect(reset == MailFilter())
    }

    @Test func markAllReadMarksWholeMailbox() throws {
        let box = testInbox()
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let second = testLetter(box: box, messageID: "2", subject: "Второй")
        let (model, gate) = openMail(mailboxes: [box], letters: [first, second])

        model.markAllRead()
        #expect(gate.letters.allSatisfy { $0.read })
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.allSatisfy { $0.read })
    }

    @Test func bulkActionsTouchEverySelectedLetter() throws {
        let box = testInbox()
        let target = testArchive()
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let second = testLetter(box: box, messageID: "2", subject: "Второй")
        let third = testLetter(box: box, messageID: "3", subject: "Третий")
        let (model, gate) = openMail(mailboxes: [target, box], letters: [first, second, third])

        let pair = [first.id, second.id]
        model.setRead(pair, read: true)
        #expect(gate.letters.filter { pair.contains($0.id) }.allSatisfy { $0.read })
        model.setFlagged(pair, flagged: true)
        #expect(gate.letters.filter { pair.contains($0.id) }.allSatisfy { $0.flagged })
        model.moveLetters([first.id], to: target.id)
        #expect(gate.letters.first { $0.id == first.id }?.mailboxID == target.id)
        model.deleteLetters([second.id, third.id])
        #expect(gate.letters.map(\.id) == [first.id])
    }

    @Test func archiveAndJunkMoveToSpecialMailboxes() throws {
        let box = testInbox()
        let archiveBox = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Archive"),
            account: "iCloud",
            name: "Archive",
            inbox: false
        )
        let junkBox = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Junk"),
            account: "iCloud",
            name: "Junk",
            inbox: false
        )
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let second = testLetter(box: box, messageID: "2", subject: "Второй")
        let (model, gate) = openMail(mailboxes: [box, archiveBox, junkBox], letters: [first, second])

        model.archiveLetter(first.id)
        #expect(gate.letters.first { $0.id == first.id }?.mailboxID == archiveBox.id)
        model.junkLetter(second.id)
        #expect(gate.letters.first { $0.id == second.id }?.mailboxID == junkBox.id)
    }

    @Test func attachmentsSaveAndAttachThroughStore() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "С файлом")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        model.openLetter(item.id)

        let attachment = DeskAttachment(id: "1-0", name: "a.pdf", mime: "application/pdf", size: 10, downloaded: true, index: 0)
        var saved = false
        model.saveAttachment(attachment, letterID: item.id, to: URL(fileURLWithPath: "/tmp/a.pdf")) { ok in saved = ok }
        #expect(saved)
        #expect(gate.savedAttachments.first?.index == 0)
        #expect(gate.savedAttachments.first?.path == "/tmp/a.pdf")

        model.composeLetter()
        var attached = false
        model.attachFile(URL(fileURLWithPath: "/tmp/b.txt")) { ok in attached = ok }
        #expect(attached)
        #expect(gate.attachedFiles.first?.path == "/tmp/b.txt")
    }

    @Test func sendingCanBeCancelledDuringDelay() throws {
        let (model, gate) = openMail()
        model.mailSendDelay = 5
        model.composeLetter()
        let id = try #require(model.outgoing?.id)
        model.sendOutgoing(subject: "Тема", body: "Текст")

        #expect(model.pendingSend?.id == id)
        #expect(gate.sends == 0)
        model.cancelPendingSend()
        #expect(model.pendingSend == nil)
        #expect(model.outgoing?.id == id)
        #expect(gate.sends == 0)
    }

    @Test func threadsGroupByNormalizedSubject() {
        let box = testInbox()
        func item(_ id: String, _ subject: String, received: TimeInterval = 0) -> DeskLetter {
            testLetter(
                box: box,
                messageID: id,
                subject: subject,
                read: id == "2",
                received: 1_800_000_000 + received
            )
        }
        #expect(MailThreads.normalize("Re: План проекта") == "план проекта")
        #expect(MailThreads.normalize("Fwd: RE: План проекта") == "план проекта")
        #expect(MailThreads.normalize("  ") == "(без темы)")
        let letters = [
            item("1", "План проекта", received: 300),
            item("2", "Re: План проекта", received: 200),
            item("3", "Другое письмо", received: 100),
        ]
        let threads = MailThreads.group(letters)
        #expect(threads.count == 2)
        #expect(threads[0].letters.map(\.messageID) == ["1", "2"])
        #expect(threads[0].unread == 1)
        #expect(threads[1].letters.count == 1)
    }

    @Test func flagColorIsStoredAndPassedToStore() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "Тема")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])

        model.setFlagColor(item.id, index: 4)
        #expect(gate.letters.first?.flagIndex == 4)
        #expect(gate.letters.first?.flagged == true)
        model.setFlagColor(item.id, index: -1)
        #expect(gate.letters.first?.flagIndex == -1)
        #expect(gate.letters.first?.flagged == false)
    }

    @Test func unreadTotalSumsAllMailboxes() throws {
        let box = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "INBOX"),
            account: "iCloud",
            name: "INBOX",
            inbox: true,
            unread: 4
        )
        let other = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Archive"),
            account: "iCloud",
            name: "Archive",
            inbox: false,
            unread: 3
        )
        let (model, _) = openMail(mailboxes: [box, other])
        #expect(model.mailUnreadTotal == 7)
    }

    @Test func pictureParsesSendersAndWritePayloadCarriesSender() throws {
        let text = #"{"mailboxes":[{"account":"iCloud","name":"INBOX","inbox":true,"unread":0}],"mailbox":{"account":"iCloud","name":"INBOX","inbox":true,"unread":0},"letters":[],"senders":[{"account":"iCloud","address":"me@icloud.com"},{"account":"Work","address":"me@work.ru"}]}"#
        let picture = try #require(MailExchange.picture(from: text))
        #expect(picture.senders.map(\.address) == ["me@icloud.com", "me@work.ru"])
        let payload = MailScript.writePayload(subject: "Т", body: "Б", sender: "me@work.ru")
        let data = try #require(payload.data(using: .utf8))
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])
        #expect(json["sender"] == "me@work.ru")
    }

    @Test func newUnreadLettersRaiseArrivalToken() throws {
        let box = testInbox()
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let (model, gate) = openMail(mailboxes: [box], letters: [first])
        let baseline = model.mailArrivalToken

        let second = DeskLetter(
            id: MailIdentity.letter(mailboxID: box.id, messageID: "2"),
            mailboxID: box.id,
            messageID: "2",
            subject: "Свежее",
            sender: "new@example.com",
            received: Date(),
            read: false,
            flagged: false
        )
        gate.letters.append(second)
        model.loadMail(force: true)

        #expect(model.mailArrivalToken == baseline + 1)
        #expect(model.mailArrived.map(\.messageID) == ["2"])
    }

    @Test func signaturesLoadWithComposeAndParse() throws {
        let parsed = MailExchange.signatures(from: #"[{"name":"Рабочая","content":"С уважением, Иван"}]"#)
        #expect(parsed?.first?.name == "Рабочая")
        let (model, gate) = openMail()
        gate.signaturesList = [DeskSignature(name: "Рабочая", content: "С уважением, Иван")]
        model.composeLetter()
        #expect(model.mailSignatures.map(\.name) == ["Рабочая"])
    }

    @Test func bodySearchAndSnippetUseLocalIndex() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "Договор")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        gate.bodies[item.id] = "Просим прислать подписанный акт сверки."
        model.openLetter(item.id)

        #expect(model.mailBodies[item.id]?.contains("акт сверки") == true)
        #expect(model.mailSnippet(for: item.id)?.contains("акт сверки") == true)
        #expect(model.mailIndexEntries[item.id]?.mailboxID == box.id)
        #expect(model.searchMailIndex(query: "акт сверки", scope: .body).map(\.id) == [item.id])
        #expect(model.searchMailIndex(query: "акт сверки", scope: .subject).isEmpty)

        let letters = [item]
        #expect(MailFilter(query: "акт сверки", scope: .body)
            .apply(to: letters, bodies: model.mailBodies).map(\.messageID) == ["1"])
        #expect(MailFilter(query: "акт сверки", scope: .subject)
            .apply(to: letters, bodies: model.mailBodies).isEmpty)
        #expect(MailFilter(query: "акт сверки", scope: .all)
            .apply(to: letters, bodies: model.mailBodies).map(\.messageID) == ["1"])
    }

    @Test func searchCacheReusesAndSeparatesQueries() throws {
        let box = testInbox()
        let subjectItem = testLetter(box: box, messageID: "1", subject: "Акт сверки", sender: "buh@example.com", received: 100)
        let bodyItem = testLetter(box: box, messageID: "2", subject: "Договор", sender: "boss@example.com", received: 200)
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))
        model.recordMailBody(letter: subjectItem, body: "Просто текст", persist: false)
        model.recordMailBody(letter: bodyItem, body: "Просим прислать АКТ сверки.", persist: false)

        let version = model.mailIndexVersion
        let byBody = model.searchMailIndex(query: "акт", scope: .body)
        #expect(byBody.map(\.id) == [bodyItem.id])
        #expect(model.mailSearchCache.count == 1)
        #expect(model.mailSearchCacheOrder == [MailSearchKey(needle: "акт", scope: .body, version: version)])

        let repeated = model.searchMailIndex(query: "  АКТ ", scope: .body)
        #expect(repeated == byBody)
        #expect(model.mailSearchCache.count == 1)
        #expect(model.mailIndexVersion == version)

        let bySubject = model.searchMailIndex(query: "акт", scope: .subject)
        #expect(bySubject.map(\.id) == [subjectItem.id])
        #expect(model.mailSearchCache.count == 2)
        #expect(model.mailSearchCacheOrder.last == MailSearchKey(needle: "акт", scope: .subject, version: version))

        #expect(model.searchMailIndex(query: "   ", scope: .all).isEmpty)
        #expect(model.mailSearchCache.count == 2)
    }

    @Test func searchCacheInvalidatesOnRecordChangeAndNewEntry() throws {
        let box = testInbox()
        let first = testLetter(box: box, messageID: "1", subject: "Первый", received: 100)
        let second = testLetter(box: box, messageID: "2", subject: "Второй", received: 200)
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))
        model.recordMailBody(letter: first, body: "старый текст", persist: false)

        #expect(model.searchMailIndex(query: "старый", scope: .body).map(\.id) == [first.id])
        #expect(model.mailSearchCache.count == 1)
        let version = model.mailIndexVersion

        model.recordMailBody(letter: first, body: "старый текст", persist: false)
        #expect(model.mailIndexVersion == version)
        #expect(model.mailSearchCache.count == 1)

        model.recordMailBody(letter: first, body: "новый текст", persist: false)
        #expect(model.mailIndexVersion == version + 1)
        #expect(model.mailSearchCache.isEmpty)
        #expect(model.mailSearchCacheOrder.isEmpty)
        #expect(model.searchMailIndex(query: "старый", scope: .body).isEmpty)
        #expect(model.searchMailIndex(query: "новый", scope: .body).map(\.id) == [first.id])

        let versionBeforeAdd = model.mailIndexVersion
        model.recordMailBody(letter: second, body: "свежий текст", persist: false)
        #expect(model.mailIndexVersion == versionBeforeAdd + 1)
        #expect(model.mailSearchCache.isEmpty)
        #expect(model.searchMailIndex(query: "свежий", scope: .body).map(\.id) == [second.id])
    }

    @Test func searchCacheInvalidatesWhenIndexLoadsFromDisk() async throws {
        let box = testInbox()
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let item = testLetter(box: box, messageID: "1", subject: "Договор", sender: "a@b.c", received: 100)
        let (model, _) = openMail(mailboxes: [box], indexFile: url)

        #expect(model.searchMailIndex(query: "акт", scope: .body).isEmpty)
        #expect(model.mailSearchCache.count == 1)
        let version = model.mailIndexVersion
        let firstLoadFinished = await waitUntil { !model.mailIndexLoading }
        #expect(firstLoadFinished)

        let stored = [
            item.id: MailIndexEntry(
                subject: item.subject,
                sender: item.sender,
                received: 100,
                mailboxID: box.id,
                messageID: "1",
                body: "подписанный акт"
            ),
        ]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(stored).write(to: url)
        model.loadMail()

        let loaded = await waitUntil { model.mailIndexEntries[item.id] != nil }
        #expect(loaded)
        #expect(model.mailIndexVersion == version + 1)
        #expect(model.mailSearchCache.isEmpty)
        #expect(model.searchMailIndex(query: "акт", scope: .body).map(\.id) == [item.id])
    }

    @Test func searchCacheInvalidatesWhenIndexIsTrimmed() throws {
        let box = testInbox()
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))
        for number in 0 ..< 2000 {
            let letter = testLetter(box: box, messageID: "\(number)", subject: "Тема \(number)", received: TimeInterval(number))
            model.recordMailBody(letter: letter, body: "тело \(number)", persist: false)
        }
        #expect(model.mailIndexEntries.count == 2000)
        let oldestID = MailIdentity.letter(mailboxID: box.id, messageID: "0")
        #expect(model.searchMailIndex(query: "тело 0", scope: .body).map(\.id) == [oldestID])
        #expect(model.mailSearchCache.count == 1)
        let version = model.mailIndexVersion

        let newest = testLetter(box: box, messageID: "2000", subject: "Тема 2000", received: 2000)
        model.recordMailBody(letter: newest, body: "тело 2000", persist: false)
        #expect(model.mailIndexEntries.count == 1500)
        #expect(model.mailIndexEntries[oldestID] == nil)
        #expect(model.mailIndexVersion == version + 1)
        #expect(model.mailSearchCache.isEmpty)
        #expect(model.searchMailIndex(query: "тело 0", scope: .body).isEmpty)
        #expect(model.searchMailIndex(query: "тело 2000", scope: .body).map(\.id) == [newest.id])
    }

    @Test func searchCacheKeepsOnlyLastEightQueries() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "Тема", received: 100)
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))
        model.recordMailBody(letter: item, body: "альфа бета", persist: false)
        let version = model.mailIndexVersion

        func key(_ needle: String) -> MailSearchKey {
            MailSearchKey(needle: needle, scope: .body, version: version)
        }
        for index in 0 ..< 9 {
            _ = model.searchMailIndex(query: "запрос \(index)", scope: .body)
        }
        #expect(model.mailSearchCache.count == MailSearchCache.limit)
        #expect(model.mailSearchCacheOrder.count == MailSearchCache.limit)
        #expect(model.mailSearchCache[key("запрос 0")] == nil)
        #expect(model.mailSearchCache[key("запрос 8")] != nil)
        #expect(model.mailSearchCacheOrder.first == key("запрос 1"))
        #expect(model.mailSearchCacheOrder.last == key("запрос 8"))

        _ = model.searchMailIndex(query: "запрос 1", scope: .body)
        #expect(model.mailSearchCache.count == MailSearchCache.limit)
        #expect(model.mailSearchCacheOrder.first == key("запрос 2"))
        #expect(model.mailSearchCacheOrder.last == key("запрос 1"))

        _ = model.searchMailIndex(query: "запрос 9", scope: .body)
        #expect(model.mailSearchCache.count == MailSearchCache.limit)
        #expect(model.mailSearchCache[key("запрос 2")] == nil)
        #expect(model.mailSearchCache[key("запрос 9")] != nil)
    }

    @Test func cachedSearchMatchesReferenceScanAcrossScopes() throws {
        let box = testInbox()
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))
        let words = ["акт", "договор", "счёт", "план", "встреча", "отчёт"]
        for number in 0 ..< 300 {
            let letter = testLetter(
                box: box,
                messageID: "\(number)",
                subject: "Тема \(number) \(words[number % words.count])",
                sender: "user\(number % 17)@example.com",
                received: TimeInterval(number)
            )
            let body = "Тело письма \(number): \(words[(number + 2) % words.count]) и \(words[(number + 4) % words.count])."
            model.recordMailBody(letter: letter, body: body, persist: false)
        }
        #expect(model.mailIndexEntries.count == 300)

        for query in ["акт", "ПЛАН", "user3", "example.com", "не найдено"] {
            for scope in MailFilter.Scope.allCases {
                let expected = model.mailIndexEntries.compactMap { (id, entry) -> DeskLetter? in
                    guard MailFilter.matches(
                        query: query,
                        scope: scope,
                        subject: entry.subject,
                        sender: entry.sender,
                        body: entry.body
                    ) else { return nil }
                    return DeskLetter(
                        id: id,
                        mailboxID: entry.mailboxID,
                        messageID: entry.messageID,
                        subject: entry.subject,
                        sender: entry.sender,
                        received: Date(timeIntervalSince1970: entry.received),
                        read: true,
                        flagged: false,
                        flagIndex: -1
                    )
                }.sorted { $0.received > $1.received }
                let first = model.searchMailIndex(query: query, scope: scope)
                #expect(first.map(\.id) == expected.map(\.id))
                let again = model.searchMailIndex(query: query, scope: scope)
                #expect(again == first)
            }
        }
    }

    @Test func mailIndexTruncatesLongBodiesToTwentyThousandCharacters() throws {
        let box = testInbox()
        let (model, _) = openMail(mailboxes: [box], indexFile: testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json"))

        let long = testLetter(box: box, messageID: "1", subject: "Длинное", received: 100)
        model.recordMailBody(letter: long, body: String(repeating: "я", count: 25_000), persist: false)
        #expect(model.mailIndexEntries[long.id]?.body.count == 20_000)

        let multiByte = testLetter(box: box, messageID: "2", subject: "Многобайтное", received: 200)
        let text = String(repeating: "я", count: 15_000)
        model.recordMailBody(letter: multiByte, body: text, persist: false)
        #expect(model.mailIndexEntries[multiByte.id]?.body == text)

        let exact = testLetter(box: box, messageID: "3", subject: "Ровно", received: 300)
        let limit = String(repeating: "a", count: 20_000)
        model.recordMailBody(letter: exact, body: limit, persist: false)
        #expect(model.mailIndexEntries[exact.id]?.body == limit)
    }

    @Test func mailIndexRoundTripSavesAndReloadsFromDisk() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "Договор", sender: "a@b.c", received: 1_800_000_100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, gate) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        gate.bodies[item.id] = "Просим прислать подписанный акт сверки."
        model.openLetter(item.id)

        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        #expect(wrote)
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        let entry = try #require(saved[item.id])
        #expect(entry.subject == "Договор")
        #expect(entry.sender == "a@b.c")
        #expect(entry.received == 1_800_000_100)
        #expect(entry.mailboxID == box.id)
        #expect(entry.messageID == "1")
        #expect(entry.body == "Просим прислать подписанный акт сверки.")

        let (reloaded, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        let loaded = await waitUntil { reloaded.mailIndexEntries == saved }
        #expect(loaded)
        #expect(reloaded.mailIndexEntries == saved)
        #expect(reloaded.mailBodies[item.id] == "Просим прислать подписанный акт сверки.")
        #expect(reloaded.mailSnippet(for: item.id)?.contains("акт сверки") == true)
        #expect(reloaded.searchMailIndex(query: "акт сверки", scope: .body).map(\.id) == [item.id])
    }

    @Test func mailIndexLoadsOlderEntriesWithoutNewFields() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "7", subject: "Старое", sender: "old@b.c", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload: [String: [String: Any]] = [
            item.id: [
                "subject": "Старое",
                "sender": "old@b.c",
                "received": 100,
                "mailboxID": box.id,
                "messageID": "7",
                "body": "Текст старого формата",
            ],
        ]
        try JSONSerialization.data(withJSONObject: payload).write(to: url)

        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        let loaded = await waitUntil { model.mailIndexEntries[item.id] != nil }
        #expect(loaded)
        #expect(model.mailIndexEntries[item.id]?.subject == "Старое")
        #expect(model.mailBodies[item.id] == "Текст старого формата")
        #expect(model.searchMailIndex(query: "старого", scope: .body).map(\.id) == [item.id])
    }

    @Test func brokenMailIndexFileIsIgnored() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{не json".utf8).write(to: url)
        let (model, gate) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        _ = await waitUntil { !model.mailIndexLoading }
        #expect(model.mailIndexEntries.isEmpty)
        #expect(model.mailBodies.isEmpty)
        gate.bodies[item.id] = "Текст"
        model.openLetter(item.id)
        #expect(model.letterBody?.body == "Текст")
        #expect(model.mailIndexEntries[item.id] != nil)

        let partialURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        try FileManager.default.createDirectory(at: partialURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"a":{"subject":"только тема"}}"#.utf8).write(to: partialURL)
        let (partial, _) = openMail(mailboxes: [box], letters: [item], indexFile: partialURL)
        _ = await waitUntil { !partial.mailIndexLoading }
        #expect(partial.mailIndexEntries.isEmpty)
    }

    @Test func mailIndexTrimsToNewest1500Past2000() throws {
        let box = testInbox()
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], indexFile: url)
        func letterID(_ number: Int) -> String {
            MailIdentity.letter(mailboxID: box.id, messageID: "\(number)")
        }
        for number in 0 ..< 2000 {
            let letter = testLetter(box: box, messageID: "\(number)", subject: "Тема \(number)", received: TimeInterval(number))
            model.recordMailBody(letter: letter, body: "тело \(number)", persist: false)
        }
        #expect(model.mailIndexEntries.count == 2000)

        let newest = testLetter(box: box, messageID: "2000", subject: "Тема 2000", received: 2000)
        model.recordMailBody(letter: newest, body: "тело 2000", persist: false)
        #expect(model.mailIndexEntries.count == 1500)
        #expect(model.mailIndexEntries[newest.id] != nil)
        #expect(model.mailIndexEntries[letterID(501)] != nil)
        #expect(model.mailIndexEntries[letterID(500)] == nil)
        #expect(model.mailIndexEntries[letterID(0)] == nil)
        #expect(model.mailBodies.count == 1500)
        #expect(model.mailBodies[newest.id] == "тело 2000")
        #expect(model.mailBodies[letterID(0)] == nil)

        model.saveMailIndex()
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved.count == 1500)
        #expect(saved[newest.id] != nil)
        #expect(saved[letterID(501)] != nil)
    }

    @Test func unchangedMailIndexRecordDoesNotRewriteFile() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        model.recordMailBody(letter: item, body: "Текст")
        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        #expect(wrote)

        let sentinel = Data("sentinel".utf8)
        try sentinel.write(to: url)
        model.recordMailBody(letter: item, body: "Текст")
        #expect(try Data(contentsOf: url) == sentinel)
    }

    @Test func deferredMailIndexRecordWritesOnlyOnSave() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        model.recordMailBody(letter: item, body: "Текст", persist: false)
        #expect(model.mailIndexEntries[item.id] != nil)
        #expect(!FileManager.default.fileExists(atPath: url.path))
        model.saveMailIndex()
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved[item.id]?.body == "Текст")
    }

    @Test func indexingFlushesMailIndexOnCompletion() async throws {
        let box = testInbox()
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let second = testLetter(box: box, messageID: "2", subject: "Второй")
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, gate) = openMail(mailboxes: [box], letters: [first, second], indexFile: url)
        gate.bodies[first.id] = "Тело первого"
        gate.bodies[second.id] = "Тело второго"
        model.startMailIndexing()
        #expect(model.mailIndexRunning)
        let finished = await waitUntil { !model.mailIndexRunning && model.mailIndexDone == 2 }
        #expect(finished)
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved.count == 2)
        #expect(saved[first.id]?.body == "Тело первого")
        #expect(saved[second.id]?.body == "Тело второго")
        #expect(model.mailBodies[second.id] == "Тело второго")
    }

    @Test func smartUnreadPictureUsesPerLetterMailbox() throws {
        let text = #"{"mailboxes":[{"account":"iCloud","name":"INBOX","inbox":true,"unread":2},{"account":"Yandex","name":"INBOX","inbox":true,"unread":1}],"mailbox":{"account":"__smart_unread__","name":"Непрочитанные","inbox":false,"unread":2},"letters":[{"id":10,"subject":"А","sender":"a@b.c","received":100,"read":false,"flagged":false,"account":"iCloud","mailbox":"INBOX"},{"id":20,"subject":"Б","sender":"d@e.f","received":90,"read":false,"flagged":false,"account":"Yandex","mailbox":"INBOX"}]}"#
        let picture = try #require(MailExchange.picture(from: text))
        #expect(picture.mailboxID == MailIdentity.smartUnreadID)
        #expect(picture.letters.map(\.mailboxID) == [
            MailIdentity.mailbox(account: "iCloud", name: "INBOX"),
            MailIdentity.mailbox(account: "Yandex", name: "INBOX"),
        ])
        #expect(MailIdentity.splitLetter(picture.letters[1].id)?.account == "Yandex")
        #expect(MailThreads.normalize("Re: test") == "test")
    }

    @Test func blockSenderAddsAddressMovesToJunkAndUnblocks() throws {
        #expect(MailAddress.address(from: "Иван <Ivan@Example.COM>") == "ivan@example.com")
        #expect(MailAddress.address(from: "plain@example.com") == "plain@example.com")

        let box = testInbox()
        let junkBox = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Junk"),
            account: "iCloud",
            name: "Junk",
            inbox: false
        )
        let item = DeskLetter(
            id: MailIdentity.letter(mailboxID: box.id, messageID: "1"),
            mailboxID: box.id,
            messageID: "1",
            subject: "Спам",
            sender: "Spam <spam@example.com>",
            received: Date(),
            read: false,
            flagged: false
        )
        let (model, gate) = openMail(mailboxes: [box, junkBox], letters: [item])
        model.mailBlockedSenders = []

        model.blockSender(of: item.id)
        #expect(model.mailBlockedSenders == ["spam@example.com"])
        #expect(model.isBlockedSender(item.sender))
        #expect(gate.letters.first?.mailboxID == junkBox.id)

        model.unblockSender("SPAM@example.com")
        #expect(model.mailBlockedSenders.isEmpty)
    }

    @Test func pingTouchesMailSoReadinessMeansMailAnswers() {
        let source = MailScript.source
        guard let handler = source.range(of: "if (op === 'ping') return ping();"),
              let ping = source.range(of: "function ping() {"),
              let accounts = source.range(of: "Mail.accounts();") else {
            Issue.record("в скрипте нет готовности через ping")
            return
        }
        #expect(handler.upperBound < ping.lowerBound)
        #expect(accounts.lowerBound > ping.lowerBound)
    }

    @Test func listLettersIsLimitedToNewestTwoHundredMessages() {
        let source = MailScript.source
        #expect(source.contains("const mailListLimit = 200;"))
        #expect(source.contains("const limit = Math.min(ids.length, mailListLimit);"))
        #expect(source.contains("const limit = Math.min(messages.length, mailListLimit);"))
    }

    @Test func threadsKeepLatestAndTitleForEverySortOrder() throws {
        let box = testInbox()
        let base: TimeInterval = 1_800_000_000
        let letters = [
            testLetter(box: box, messageID: "1", subject: "Re: План", sender: "b@example.com", flagged: true, received: base + 100),
            testLetter(box: box, messageID: "2", subject: "План", sender: "a@example.com", read: true, received: base + 300),
            testLetter(box: box, messageID: "3", subject: "Fwd: План", sender: "c@example.com", read: true, received: base + 200),
            testLetter(box: box, messageID: "4", subject: "Другое", sender: "a@example.com", read: true, received: base + 50),
        ]
        let expected = try #require(letters.first { $0.messageID == "2" })
        for order in MailFilter.SortOrder.allCases {
            let sorted = MailFilter(sort: order).apply(to: letters)
            let threads = MailThreads.group(sorted)
            let thread = try #require(threads.first { $0.id == "план" })
            #expect(thread.letters.count == 3)
            #expect(thread.latest.id == expected.id)
            #expect(thread.latest.received == expected.received)
            #expect(thread.subject == expected.subject)
        }
        let direct = MailThread(id: "т", subject: "План", letters: Array(letters.reversed()))
        #expect(direct.latest.messageID == "2")
        #expect(MailFilter.matches(query: "план", scope: .subject, subject: "Re: План", sender: "", body: ""))
        #expect(!MailFilter.matches(query: "план", scope: .body, subject: "Re: План", sender: "", body: "другое"))
    }

    @Test func scriptQueueRunsOperationsOneAtATime() async {
        let runner = RecordingScriptRunner()
        let queue = MailScriptQueue(runner: runner)
        let results = await withTaskGroup(of: MailScriptReport.self) { group in
            for index in 0 ..< 4 {
                group.addTask {
                    await queue.run(
                        operation: "op\(index)",
                        arguments: ["arg\(index)"],
                        input: "in\(index)",
                        timeout: 10
                    )
                }
            }
            var collected: [MailScriptReport] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }
        #expect(results.compactMap(\.text).sorted() == ["op0", "op1", "op2", "op3"])
        #expect(runner.peakActive == 1)
        #expect(runner.recorded.count == 4)
        #expect(runner.recorded.allSatisfy { $0.timeout == 10 })
        #expect(runner.recorded.allSatisfy { $0.arguments.count == 1 && $0.input.hasPrefix("in") })
    }

    @Test func rfcIDNormalizesBracketsWhitespaceAndKeepsCase() {
        #expect(MailRFCID.normalized("<abc@host>") == "abc@host")
        #expect(MailRFCID.normalized("  <AbC@Host.RU>\n") == "AbC@Host.RU")
        #expect(MailRFCID.normalized("<id@host> ") == "id@host")
        #expect(MailRFCID.normalized("abc@host") == "abc@host")
        #expect(MailRFCID.normalized("<<id@host>>") == "id@host")
        #expect(MailRFCID.normalized("  ") == nil)
        #expect(MailRFCID.normalized("<>") == nil)
        #expect(MailRFCID.normalized("<  >") == nil)
        #expect(MailRFCID.normalized("") == nil)
        #expect(MailRFCID.normalized(nil) == nil)
    }

    @Test func exchangeReadsRFCIDFromLetterAndPicture() throws {
        let mailboxID = MailIdentity.mailbox(account: "iCloud", name: "INBOX")
        let withID = #"{"id":7,"subject":"Тема","sender":"a@b.c","received":10,"read":false,"flagged":false,"body":"Текст","rfcID":" <RFC-1@Mail.Example> "}"#
        let parsed = try #require(MailExchange.letter(from: withID, mailboxID: mailboxID))
        #expect(parsed.letter.rfcID == "RFC-1@Mail.Example")
        #expect(parsed.letter.messageID == "7")
        let without = #"{"id":8,"subject":"Тема","sender":"a@b.c","received":10,"read":false,"flagged":false,"body":"Текст"}"#
        #expect(MailExchange.letter(from: without, mailboxID: mailboxID)?.letter.rfcID == nil)
        let empty = #"{"id":9,"subject":"Тема","sender":"a@b.c","received":10,"read":false,"flagged":false,"body":"Текст","rfcID":""}"#
        #expect(MailExchange.letter(from: empty, mailboxID: mailboxID)?.letter.rfcID == nil)
        let pictureJSON = #"{"mailboxes":[{"account":"iCloud","name":"INBOX","inbox":true}],"mailbox":{"account":"iCloud","name":"INBOX","inbox":true},"letters":[{"id":1,"subject":"А","sender":"a@b.c","received":10,"read":false,"flagged":false,"rfcID":"<pic@host>"},{"id":2,"subject":"Б","sender":"a@b.c","received":20,"read":false,"flagged":false}]}"#
        let picture = try #require(MailExchange.picture(from: pictureJSON))
        #expect(picture.letters.first { $0.messageID == "1" }?.rfcID == "pic@host")
        #expect(picture.letters.first { $0.messageID == "2" }?.rfcID == nil)
    }

    @Test func mailIndexSavesAndLoadsRFCID() async throws {
        let box = testInbox()
        let base = testLetter(box: box, messageID: "1", subject: "Договор", received: 100)
        let withRFC = DeskLetter(
            id: base.id,
            mailboxID: base.mailboxID,
            messageID: base.messageID,
            subject: base.subject,
            sender: base.sender,
            received: base.received,
            read: base.read,
            flagged: base.flagged,
            rfcID: "<abc@Example.Ru>"
        )
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], indexFile: url)
        model.recordMailBody(letter: withRFC, body: "Текст письма")

        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        #expect(wrote)
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved[base.id]?.rfcID == "abc@Example.Ru")
        #expect(model.searchMailIndex(query: "текст", scope: .body).first?.rfcID == "abc@Example.Ru")

        let (reloaded, _) = openMail(mailboxes: [box], indexFile: url)
        let loaded = await waitUntil { reloaded.mailIndexEntries[base.id] != nil }
        #expect(loaded)
        #expect(reloaded.mailIndexEntries[base.id]?.rfcID == "abc@Example.Ru")
        #expect(reloaded.searchMailIndex(query: "текст", scope: .body).first?.rfcID == "abc@Example.Ru")
    }

    @Test func oldMailIndexWithoutRFCIDLoadsAsNilAndNewFieldDecodes() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "7", subject: "Старое", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let payload: [String: [String: Any]] = [
            item.id: [
                "subject": "Старое",
                "sender": "old@b.c",
                "received": 100,
                "mailboxID": box.id,
                "messageID": "7",
                "body": "Текст старого формата",
            ],
        ]
        try JSONSerialization.data(withJSONObject: payload).write(to: url)

        let (model, _) = openMail(mailboxes: [box], indexFile: url)
        let loaded = await waitUntil { model.mailIndexEntries[item.id] != nil }
        #expect(loaded)
        #expect(model.mailIndexEntries[item.id]?.rfcID == nil)
        #expect(model.mailBodies[item.id] == "Текст старого формата")

        let decodedOld = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(decodedOld[item.id]?.rfcID == nil)
        // Старый индекс без новых ключей: неизвестно, а не false/ноль.
        #expect(model.mailIndexEntries[item.id]?.read == nil)
        #expect(model.mailIndexEntries[item.id]?.flagged == nil)
        #expect(model.mailIndexEntries[item.id]?.attachmentCount == nil)
        #expect(decodedOld[item.id]?.read == nil)
        #expect(decodedOld[item.id]?.flagged == nil)
        #expect(decodedOld[item.id]?.attachmentCount == nil)
        let newEntry = MailIndexEntry(
            subject: "Старое",
            sender: "old@b.c",
            received: 100,
            mailboxID: box.id,
            messageID: "7",
            body: "Текст",
            rfcID: "<new@host>",
            read: true,
            flagged: true,
            attachmentCount: 2
        )
        let decodedNew = try JSONDecoder().decode(
            [String: MailIndexEntry].self,
            from: JSONEncoder().encode([item.id: newEntry])
        )
        #expect(decodedNew[item.id]?.rfcID == "<new@host>")
        #expect(decodedNew[item.id]?.read == true)
        #expect(decodedNew[item.id]?.flagged == true)
        #expect(decodedNew[item.id]?.attachmentCount == 2)
    }

    @Test func recordedLetterStoresFlagsAndKnownAttachmentCount() async throws {
        let box = testInbox()
        let base = DeskLetter(
            id: MailIdentity.letter(mailboxID: box.id, messageID: "8"),
            mailboxID: box.id,
            messageID: "8",
            subject: "С флажком",
            sender: "a@b.c",
            received: Date(timeIntervalSince1970: 200),
            read: true,
            flagged: true
        )
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], indexFile: url)

        model.recordMailBody(letter: base, body: "Текст", attachments: 2)
        #expect(model.mailIndexEntries[base.id]?.read == true)
        #expect(model.mailIndexEntries[base.id]?.flagged == true)
        #expect(model.mailIndexEntries[base.id]?.attachmentCount == 2)

        // Без списка вложений прежнее число сохраняется, а не обнуляется.
        model.recordMailBody(letter: base, body: "Текст", attachments: nil)
        #expect(model.mailIndexEntries[base.id]?.attachmentCount == 2)

        // Без пометки — известный false, а не nil.
        let plain = DeskLetter(
            id: base.id,
            mailboxID: base.mailboxID,
            messageID: base.messageID,
            subject: base.subject,
            sender: base.sender,
            received: base.received,
            read: true,
            flagged: false
        )
        model.recordMailBody(letter: plain, body: "Текст", attachments: nil)
        #expect(model.mailIndexEntries[base.id]?.flagged == false)
    }

    @Test func emptyAttachmentListFromLetterIsKnownZero() {
        let box = testInbox()
        let letter = testLetter(box: box, messageID: "9", subject: "Без вложений")
        let body = DeskLetterBody(letter: letter, body: "Текст", attachmentsKnown: true)
        #expect(body.attachmentsKnown)
        #expect(body.attachments.isEmpty)
        let unknown = DeskLetterBody(letter: letter, body: "Текст")
        #expect(!unknown.attachmentsKnown)
    }

    @Test func repeatedRecordWithoutRFCIDKeepsStoredRFCID() async throws {
        let box = testInbox()
        let base = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let withRFC = DeskLetter(
            id: base.id,
            mailboxID: base.mailboxID,
            messageID: base.messageID,
            subject: base.subject,
            sender: base.sender,
            received: base.received,
            read: base.read,
            flagged: base.flagged,
            rfcID: "keep@host"
        )
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], indexFile: url)
        model.recordMailBody(letter: withRFC, body: "Текст")
        #expect(model.mailIndexEntries[base.id]?.rfcID == "keep@host")

        model.recordMailBody(letter: base, body: "Текст")
        #expect(model.mailIndexEntries[base.id]?.rfcID == "keep@host")
        model.recordMailBody(letter: base, body: "Новый текст")
        #expect(model.mailIndexEntries[base.id]?.rfcID == "keep@host")
        let wrote = await waitUntil {
            guard let data = try? Data(contentsOf: url),
                  let saved = try? JSONDecoder().decode([String: MailIndexEntry].self, from: data) else { return false }
            return saved[base.id]?.body == "Новый текст"
        }
        #expect(wrote)
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved[base.id]?.rfcID == "keep@host")

        model.recordMailBody(letter: withRFC, body: "Ещё текст")
        #expect(model.mailIndexEntries[base.id]?.rfcID == "keep@host")
    }

    @Test func openingLetterWithRFCIDStoresItInIndex() async throws {
        let box = testInbox()
        let base = testLetter(box: box, messageID: "1", subject: "Письмо", received: 100)
        let letter = DeskLetter(
            id: base.id,
            mailboxID: base.mailboxID,
            messageID: base.messageID,
            subject: base.subject,
            sender: base.sender,
            received: base.received,
            read: base.read,
            flagged: base.flagged,
            rfcID: "<open@Host>"
        )
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, gate) = openMail(mailboxes: [box], letters: [letter], indexFile: url)
        gate.bodies[base.id] = "Текст письма"
        model.openLetter(base.id)

        #expect(model.letterBody?.letter.rfcID == "<open@Host>")
        #expect(model.letterBody?.letter.messageID == "1")
        #expect(model.mailIndexEntries[base.id]?.rfcID == "open@Host")
        let wrote = await waitUntil { FileManager.default.fileExists(atPath: url.path) }
        #expect(wrote)
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved[base.id]?.rfcID == "open@Host")
    }

    @Test func connectingMailDoesNotLoadBeforeFirstFrame() {
        var snapshot = DeskSnapshot.empty
        snapshot.settings.place = Place(section: .mail, taskLayout: .board, cardID: nil)
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let gate = FakeMail()
        gate.access = .full
        gate.mailboxes = [testInbox()]
        model.use(gate)
        #expect(gate.reads == 0)
        #expect(model.mailLink == .notConnected)
        model.loadMail()
        #expect(gate.reads == 1)
    }

    @Test func mailPictureCacheSkipsRepeatedLoadsWithinTTLAndRefreshesAfterExpiry() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let model = DeskModel.sample()
        model.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let gate = FakeMail()
        gate.access = .full
        gate.mailboxes = [box]
        gate.letters = [item]
        var now = Date(timeIntervalSince1970: 1_000)
        model.mailCacheNow = { now }
        model.use(gate)
        model.show(section: .mail)
        #expect(gate.reads == 1)

        model.show(section: .today)
        model.show(section: .mail)
        #expect(gate.reads == 1)

        now = Date(timeIntervalSince1970: 1_060)
        model.loadMail()
        #expect(gate.reads == 1)

        model.loadMail(force: true)
        #expect(gate.reads == 2)

        now = Date(timeIntervalSince1970: 1_060 + 181)
        model.loadMail()
        #expect(gate.reads == 3)
    }

    @Test func mailPictureCacheKeepsEveryMailboxWithinTTL() {
        let box = testInbox()
        let target = testArchive()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box, target], letters: [item])
        #expect(gate.reads == 1)

        model.showMailbox(target.id)
        #expect(gate.reads == 2)
        model.showMailbox(box.id)
        #expect(gate.reads == 2)
        model.showMailbox(target.id)
        #expect(gate.reads == 2)
    }

    @Test func letterActionsUpdateCachedMailPictureWithoutReload() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        #expect(gate.reads == 1)

        model.toggleRead(item.id)
        model.toggleFlag(item.id)
        model.show(section: .today)
        model.show(section: .mail)
        #expect(gate.reads == 1)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.first?.read == true)
        #expect(picture.letters.first?.flagged == true)
    }

    @Test func markAllReadUpdatesCachedMailPicture() throws {
        let box = testInbox()
        let first = testLetter(box: box, messageID: "1", subject: "Первый")
        let second = testLetter(box: box, messageID: "2", subject: "Второй")
        let (model, gate) = openMail(mailboxes: [box], letters: [first, second])
        #expect(gate.reads == 1)
        model.markAllRead()
        model.show(section: .today)
        model.show(section: .mail)
        #expect(gate.reads == 1)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.allSatisfy { $0.read })
    }

    @Test func moveDropsLetterFromCacheAndInvalidatesTargetMailbox() throws {
        let box = testInbox()
        let target = testArchive()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box, target], letters: [item])
        #expect(gate.reads == 1)
        model.showMailbox(target.id)
        #expect(gate.reads == 2)
        model.showMailbox(box.id)
        #expect(gate.reads == 2)

        model.moveLetter(item.id, to: target.id)
        model.showMailbox(box.id)
        model.showMailbox(target.id)
        #expect(gate.reads == 3)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(picture.letters.map(\.id) == [item.id])
    }

    @Test func sendingMailReloadsMailboxWithForce() throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        #expect(gate.reads == 1)
        model.replyToLetter(item.id)
        model.sendOutgoing(subject: "Ответ", body: "Текст", to: "a@b.c")
        #expect(gate.sends == 1)
        #expect(gate.reads == 2)
    }

    @Test func mailSnippetCacheUpdatesWhenBodyChanges() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, _) = openMail(mailboxes: [box], letters: [item])
        model.recordMailBody(letter: item, body: "Первое тело", persist: false)
        #expect(model.mailSnippet(for: item.id) == "Первое тело")
        model.recordMailBody(letter: item, body: "Второе тело", persist: false)
        #expect(model.mailSnippet(for: item.id) == "Второе тело")
        #expect(model.mailSnippet(for: "нет-такого") == nil)
    }

    @Test func mailProjectionCachesAndRebuildsOnLetterAndCardChanges() throws {
        let box = testInbox()
        let first = DeskLetter(
            id: MailIdentity.letter(mailboxID: box.id, messageID: "1"),
            mailboxID: box.id,
            messageID: "1",
            subject: "План",
            sender: "a@b.c",
            received: Date(timeIntervalSince1970: 200),
            read: false,
            flagged: false,
            rfcID: "plan@host"
        )
        let second = testLetter(box: box, messageID: "2", subject: "Re: План", received: 100)
        let (model, _) = openMail(mailboxes: [box], letters: [first, second])

        let initial = model.mailProjection(filter: MailFilter(), showBlocked: false, searchAllMailboxes: false)
        #expect(initial.letters.map(\.id) == [first.id, second.id])
        #expect(initial.threads.count == 1)
        #expect(initial.threads.first?.letters.count == 2)
        #expect(initial.linkedLetterIDs.isEmpty)
        let cached = model.mailProjection(filter: MailFilter(), showBlocked: false, searchAllMailboxes: false)
        #expect(cached == initial)

        model.toggleRead(first.id)
        let read = model.mailProjection(filter: MailFilter(), showBlocked: false, searchAllMailboxes: false)
        #expect(read.letters.first { $0.id == first.id }?.read == true)

        let link = TaskLetterLink(rfcID: "plan@host", account: "iCloud", mailbox: "INBOX", appID: "1", subject: "План")
        model.cards.append(WorkCard(id: "T-1", title: "Задача", column: .new, quadrant: 1, letters: [link]))
        let linked = model.mailProjection(filter: MailFilter(linkedOnly: true), showBlocked: false, searchAllMailboxes: false)
        #expect(linked.letters.map(\.id) == [first.id])
        #expect(linked.linkedLetterIDs == [first.id])
        #expect(linked.linkedThreads == ["план"])
    }

    @Test func deferredMailIndexSaveWritesAfterDebounce() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        model.mailIndexDebounce = 0.05
        model.recordMailBody(letter: item, body: "Первая версия")
        model.recordMailBody(letter: item, body: "Вторая версия")
        #expect(!FileManager.default.fileExists(atPath: url.path))
        let wrote = await waitUntil {
            guard let data = try? Data(contentsOf: url),
                  let saved = try? JSONDecoder().decode([String: MailIndexEntry].self, from: data) else { return false }
            return saved[item.id]?.body == "Вторая версия"
        }
        #expect(wrote)
    }

    @Test func flushMailIndexWritesLatestSnapshotImmediately() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        model.mailIndexDebounce = 30
        model.recordMailBody(letter: item, body: "Первая версия")
        model.recordMailBody(letter: item, body: "Вторая версия")
        #expect(!FileManager.default.fileExists(atPath: url.path))
        await model.flushMailIndex()
        #expect(FileManager.default.fileExists(atPath: url.path))
        let saved = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(saved[item.id]?.body == "Вторая версия")
    }

    @Test func mailIndexDecodesInBackgroundLoadsOnceAndSearchWorks() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "Договор", sender: "a@b.c", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let entry = MailIndexEntry(
            subject: item.subject,
            sender: item.sender,
            received: 100,
            mailboxID: box.id,
            messageID: "1",
            body: "подписанный акт сверки"
        )
        let gate = MailIndexReadGate(stored: [item.id: entry])
        let model = DeskModel.sample()
        model.mailIndexFileURL = url
        model.mailIndexReader = { file in gate.read(file) }
        let fake = FakeMail()
        fake.access = .full
        fake.mailboxes = [box]
        fake.letters = [item]
        model.use(fake)
        model.show(section: .mail)
        #expect(model.mailIndexEntries.isEmpty)
        let started = await waitUntil { gate.starts == 1 }
        #expect(started)
        model.loadMail()
        model.loadMail(force: true)
        #expect(gate.starts == 1)
        gate.release()
        let loaded = await waitUntil { model.mailIndexEntries[item.id] != nil }
        #expect(loaded)
        #expect(model.mailBodies[item.id] == "подписанный акт сверки")
        #expect(model.searchMailIndex(query: "акт", scope: .body).map(\.id) == [item.id])
        #expect(gate.starts == 1)
    }

    @Test func mailIndexLoadMergesEntriesRecordedWhileDecoding() async throws {
        let box = testInbox()
        let storedItem = testLetter(box: box, messageID: "1", subject: "Старое", received: 100)
        let freshItem = testLetter(box: box, messageID: "2", subject: "Новое", received: 200)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let storedEntry = MailIndexEntry(
            subject: storedItem.subject,
            sender: storedItem.sender,
            received: 100,
            mailboxID: box.id,
            messageID: "1",
            body: "старое тело"
        )
        let gate = MailIndexReadGate(stored: [storedItem.id: storedEntry])
        let model = DeskModel.sample()
        model.mailIndexFileURL = url
        model.mailIndexReader = { file in gate.read(file) }
        let fake = FakeMail()
        fake.access = .full
        fake.mailboxes = [box]
        fake.letters = [storedItem, freshItem]
        model.use(fake)
        model.show(section: .mail)
        let started = await waitUntil { gate.starts == 1 }
        #expect(started)
        model.recordMailBody(letter: freshItem, body: "свежее тело", persist: false)
        #expect(model.mailIndexEntries[freshItem.id] != nil)
        gate.release()
        let loaded = await waitUntil { model.mailIndexEntries[storedItem.id] != nil }
        #expect(loaded)
        #expect(model.mailIndexEntries[freshItem.id]?.body == "свежее тело")
        #expect(model.mailBodies[storedItem.id] == "старое тело")
        #expect(model.searchMailIndex(query: "свежее", scope: .body).map(\.id) == [freshItem.id])
        #expect(model.searchMailIndex(query: "старое", scope: .body).map(\.id) == [storedItem.id])
    }

    @Test func mailIndexProgressChangesDoNotPublishDeskModel() {
        let model = DeskModel.sample()
        var changes = 0
        let cancellable = model.objectWillChange.sink { _ in changes += 1 }
        model.mailIndexProgress.done = 3
        model.mailIndexProgress.total = 10
        model.mailIndexProgress.running = true
        #expect(changes == 0)
        #expect(model.mailIndexDone == 3)
        #expect(model.mailIndexTotal == 10)
        #expect(model.mailIndexRunning)
        cancellable.cancel()
    }

    @Test func indexingBatchesModelPublishingAndKeepsSearchResults() async throws {
        let box = testInbox()
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let letters = (0 ..< 12).map {
            testLetter(box: box, messageID: "\($0)", subject: "Тема \($0)", received: TimeInterval($0))
        }
        let (model, gate) = openMail(mailboxes: [box], letters: letters, indexFile: url)
        for letter in letters {
            gate.bodies[letter.id] = "тело письма \(letter.messageID)"
        }
        var changes = 0
        let cancellable = model.objectWillChange.sink { _ in changes += 1 }
        model.startMailIndexing()
        let finished = await waitUntil { !model.mailIndexRunning && model.mailIndexDone == letters.count }
        #expect(finished)
        #expect(changes <= 4)
        #expect(model.mailBodies[letters[0].id] == "тело письма 0")
        let last = try #require(letters.last)
        #expect(model.searchMailIndex(query: "тело письма \(last.messageID)", scope: .body).map(\.id) == [last.id])
        cancellable.cancel()
    }

    @Test func flushMailIndexIsRepeatableAndHandlesEmptyPending() async throws {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План", received: 100)
        let url = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        let (model, _) = openMail(mailboxes: [box], letters: [item], indexFile: url)
        #expect(!model.mailIndexNeedsFlush)
        model.mailIndexDebounce = 30
        model.recordMailBody(letter: item, body: "Первая", persist: false)
        #expect(model.mailIndexNeedsFlush)
        await model.flushMailIndex()
        #expect(FileManager.default.fileExists(atPath: url.path))
        let first = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(first[item.id]?.body == "Первая")
        await model.flushMailIndex()
        let repeated = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(repeated == first)
        model.recordMailBody(letter: item, body: "Вторая", persist: false)
        await model.flushMailIndex()
        let second = try JSONDecoder().decode([String: MailIndexEntry].self, from: Data(contentsOf: url))
        #expect(second[item.id]?.body == "Вторая")
    }

    @Test func scriptLetterReadsMessageIdOnlyInSingleLetterOperation() {
        let source = MailScript.source
        guard let letterStart = source.range(of: "function letter(Mail, account, name, id)"),
              let letterEnd = source.range(of: "function reply(Mail, account, name, id, all)"),
              let rowStart = source.range(of: "function letterRow(message)"),
              let rowEnd = source.range(of: "function flagIndexValue") else {
            Issue.record("в скрипте нет операции letter или letterRow")
            return
        }
        let letterBody = source[letterStart.lowerBound ..< letterEnd.lowerBound]
        #expect(letterBody.contains("message.messageId()"))
        #expect(letterBody.contains("row.rfcID = rfcID"))
        let rowBody = source[rowStart.lowerBound ..< rowEnd.lowerBound]
        #expect(!rowBody.contains("messageId()"))
    }

    @Test func failedReloadKeepsShownLettersAndReportsIssue() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item])
        guard case .connected(let first) = model.mailLink else {
            Issue.record("почта не открылась")
            return
        }
        #expect(model.mailIssue == nil)
        gate.access = .denied
        model.loadMail(force: true)
        guard case .connected(let kept) = model.mailLink else {
            Issue.record("письма стёрлись при сбое")
            return
        }
        #expect(kept == first)
        #expect(model.mailIssue == .automationDenied)
        #expect(model.mailLastLoaded != nil)
        #expect(model.mailChecking == false)
    }

    @Test func emptyMailboxListShowsNoAccounts() {
        let (model, _) = openMail()
        #expect(model.mailIssue == .noAccounts)
        #expect(model.mailStatus.connected == false)
        #expect(model.mailStatus.issue == .noAccounts)
    }

    @Test func mailStatusSummarizesAccountsMailboxesUnreadAndTime() {
        let cloud = testInbox()
        let google = DeskMailbox(
            id: MailIdentity.mailbox(account: "Google", name: "INBOX"),
            account: "Google",
            name: "INBOX",
            inbox: true,
            unread: 2
        )
        let cloudUnread = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "INBOX"),
            account: "iCloud",
            name: "INBOX",
            inbox: true,
            unread: 3
        )
        let cloudArchive = DeskMailbox(
            id: MailIdentity.mailbox(account: "iCloud", name: "Archive"),
            account: "iCloud",
            name: "Archive",
            inbox: false,
            unread: 4
        )
        let (model, _) = openMail(mailboxes: [cloudUnread, cloudArchive, google], letters: [testLetter(box: cloud, messageID: "1", subject: "План")])
        let status = model.mailStatus
        #expect(status.connected)
        #expect(status.issue == nil)
        #expect(status.accounts == 2)
        #expect(status.mailboxes == 3)
        #expect(status.unread == 5)
        #expect(status.lastLoaded != nil)
        #expect(status.checking == false)
    }

    @Test func recheckMailWorksOutsideMailSection() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, gate) = openMail(mailboxes: [box], letters: [item], section: .setup)
        #expect(gate.reads == 0)
        model.recheckMail()
        #expect(gate.reads == 1)
        #expect(model.mailIssue == nil)
        guard case .connected(let picture) = model.mailLink else {
            Issue.record("повторная проверка не загрузила письма")
            return
        }
        #expect(picture.letters.count == 1)
    }

    @Test func recheckMailWithoutStoreReportsIssue() {
        let model = DeskModel.sample()
        model.recheckMail()
        #expect(model.mailIssue != nil)
        #expect(model.mailChecking == false)
    }

    @Test func autoIndexStartsAfterLoadWhenEnabled() {
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let (model, _) = openMail(mailboxes: [box], letters: [item])
        model.stopMailIndexing()
        model.mailAutoIndexEnabled = true
        model.loadMail(force: true)
        #expect(model.mailIndexProgress.total == 1)
        model.stopMailIndexing()
        model.mailAutoIndexEnabled = false
    }

    @Test func mailCacheHydratesFreshSnapshotWithoutJXAAndSkipsSecondLoadDuringPrefetch() {
        let cacheURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-cache.json")
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let first = DeskModel.sample()
        first.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        first.mailCacheFileURL = cacheURL
        let seed = FakeMail()
        seed.access = .full
        seed.mailboxes = [box]
        seed.letters = [item]
        first.use(seed)
        first.show(section: .mail)
        #expect(seed.reads == 1)
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))

        let second = DeskModel.sample()
        second.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index.json")
        second.mailCacheFileURL = cacheURL
        let gate = FakeMail()
        gate.access = .full
        gate.mailboxes = [box]
        gate.letters = [item]
        second.use(gate)
        second.show(section: .mail)
        #expect(gate.reads == 0)
        guard case .connected(let picture) = second.mailLink else {
            Issue.record("снимок почты не гидратирован")
            return
        }
        #expect(picture.letters.count == 1)
        #expect(second.mailLastLoaded != nil)
        #expect(second.knownMailIDs == nil)

        let pending = DeskModel.sample()
        let pendingGate = FakeMail()
        pendingGate.access = .full
        pendingGate.mailboxes = [box]
        pendingGate.letters = [item]
        pending.use(pendingGate)
        pending.mailChecking = true
        pending.show(section: .mail)
        #expect(pendingGate.reads == 0)
    }

    @Test func mailFailureOnAutomationDeniedResetsHydratedSnapshotAndRemovesCache() {
        let cacheURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-cache-reset.json")
        let box = testInbox()
        let item = testLetter(box: box, messageID: "1", subject: "План")
        let first = DeskModel.sample()
        first.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index-reset.json")
        first.mailCacheFileURL = cacheURL
        let seed = FakeMail()
        seed.access = .full
        seed.mailboxes = [box]
        seed.letters = [item]
        first.use(seed)
        first.show(section: .mail)
        #expect(seed.reads == 1)
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))

        let second = DeskModel.sample()
        second.mailIndexFileURL = testTempURL(prefix: "desk-mail-tests", filename: "mail-index-reset.json")
        second.mailCacheFileURL = cacheURL
        second.mailCacheTTL = 0
        let denied = FakeMail()
        denied.access = .denied
        second.use(denied)
        second.show(section: .mail)

        #expect(second.mailLink == .notConnected)
        #expect(second.mailIssue == .automationDenied)
        #expect(second.mailLastLoaded == nil)
        #expect(second.mailChecking == false)
        #expect(!second.mailHydratedFromCache)
        #expect(second.letterBody == nil)
        #expect(second.selectedLetterID == nil)
        #expect(second.outgoing == nil)
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }
}

private final class MailIndexReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private var startsValue = 0
    private let releaseSignal = DispatchSemaphore(value: 0)
    private let stored: [String: MailIndexEntry]

    init(stored: [String: MailIndexEntry]) {
        self.stored = stored
    }

    func read(_ file: URL) -> [String: MailIndexEntry]? {
        lock.lock()
        startsValue += 1
        lock.unlock()
        _ = releaseSignal.wait(timeout: .now() + 5)
        return stored
    }

    func release() {
        releaseSignal.signal()
    }

    var starts: Int {
        lock.lock()
        defer { lock.unlock() }
        return startsValue
    }
}

private final class RecordingScriptRunner: MailScriptRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var peak = 0
    private var calls: [(operation: String, arguments: [String], input: String, timeout: TimeInterval)] = []

    func run(operation: String, arguments: [String], input: String, timeout: TimeInterval) -> MailScriptReport {
        lock.lock()
        active += 1
        peak = max(peak, active)
        calls.append((operation, arguments, input, timeout))
        lock.unlock()
        Thread.sleep(forTimeInterval: 0.05)
        lock.lock()
        active -= 1
        lock.unlock()
        return .success(operation)
    }

    var peakActive: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    var recorded: [(operation: String, arguments: [String], input: String, timeout: TimeInterval)] {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }
}
