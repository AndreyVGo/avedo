import Foundation
import Testing
@testable import AvedoCore

struct SpotlightPlanTests {
    private func note(
        id: String,
        title: String,
        folder: String = "Работа",
        protected: Bool = false,
        body: String = ""
    ) -> NotesIndexEntry {
        NotesIndexEntry(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: folder,
            title: title,
            created: 1,
            modified: 2,
            protected: protected,
            body: body
        )
    }

    private func mail(
        subject: String,
        sender: String = "a@b.c",
        body: String = ""
    ) -> MailIndexEntry {
        MailIndexEntry(
            subject: subject,
            sender: sender,
            received: 1,
            mailboxID: "box",
            messageID: "1",
            body: body
        )
    }

    @Test func planKeepsOnlyAllowedKindsWithStableIdentifiers() {
        let long = String(repeating: "договор ", count: 40) + "\nвторая строка"
        let cards = [
            WorkCard(id: "T-1", title: "  Договор  ", column: .new, quadrant: 1, description: long),
            WorkCard(id: "T-2", title: "   ", column: .new, quadrant: 1, description: "пустая"),
        ]
        let notes = [
            note(id: "n1", title: "План", body: "Текст заметки\nещё строка"),
            note(id: "n2", title: "Секрет", protected: true, body: "Тело защищённой"),
            note(id: "n3", title: "   "),
        ]
        let mail = [
            "m1": mail(subject: "Договор", sender: "a@b.c", body: "Отправляю договор"),
            "m2": mail(subject: "   "),
        ]

        let plan = SpotlightIndexPlan.build(cards: cards, notes: notes, mail: mail)
        #expect(SpotlightIndexPlan.domainIdentifier == "com.avedo.mac.items")
        #expect(plan.items.map(\.id) == [
            "avedo.mail.m1",
            "avedo.note.n1",
            "avedo.note.n2",
            "avedo.task.T-1",
        ])
        #expect(Set(plan.items.map(\.id)).count == plan.items.count)

        let task = plan.items.first { $0.sourceID == "T-1" }
        #expect(task?.kind == .task)
        #expect(task?.title == "Договор")
        #expect(task?.summary.isEmpty == false)
        #expect(task.map { $0.summary.count <= SpotlightIndexPlan.summaryLimit } == true)
        #expect(task?.summary.contains("вторая строка") == false)

        let protectedNote = plan.items.first { $0.sourceID == "n2" }
        #expect(protectedNote?.summary == "Работа")

        let letter = plan.items.first { $0.sourceID == "m1" }
        #expect(letter?.title == "Договор")
        #expect(letter?.summary.contains("a@b.c") == true)

        for item in plan.items {
            #expect(!item.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(item.summary.count <= SpotlightIndexPlan.summaryLimit)
            #expect(!item.summary.contains("\n"))
        }
    }

    @Test func snippetIsOneLineAndBounded() {
        let text = "  строка   с\tпробелами\nи переносом  "
        #expect(SpotlightIndexPlan.snippet(text) == "строка с пробелами и переносом")
        let long = String(repeating: "a", count: 300)
        let short = SpotlightIndexPlan.snippet(long)
        #expect(short.count == SpotlightIndexPlan.summaryLimit)
        #expect(short.hasSuffix("…"))
        #expect(!short.contains("\n"))
    }

    @Test func emptyPlanHasNoItems() {
        let plan = SpotlightIndexPlan.build(cards: [], notes: [], mail: [:])
        #expect(plan.isEmpty)
        #expect(plan.identifiers.isEmpty)
    }
}

struct SpotlightDeepLinkTests {
    @Test func parsesTaskNoteAndMail() {
        #expect(SpotlightDeepLink.parse("avedo.task.T-1") == .task("T-1"))
        #expect(SpotlightDeepLink.parse("avedo.note.x-coredata://ABC/ICNote/p1") == .note("x-coredata://ABC/ICNote/p1"))
        #expect(SpotlightDeepLink.parse("avedo.mail.box:1") == .mail("box:1"))
    }

    @Test func ignoresBrokenIdentifiers() {
        #expect(SpotlightDeepLink.parse(nil) == nil)
        #expect(SpotlightDeepLink.parse("") == nil)
        #expect(SpotlightDeepLink.parse("   ") == nil)
        #expect(SpotlightDeepLink.parse("avedo.task.") == nil)
        #expect(SpotlightDeepLink.parse("com.avedo.mac.items") == nil)
        #expect(SpotlightDeepLink.parse("other.task.T-1") == nil)
    }
}

@MainActor
struct SpotlightDeepLinkQueueTests {
    @Test func queueHoldsLinksUntilModelIsReady() {
        let queue = SpotlightDeepLinkQueue()
        #expect(queue.isEmpty)
        queue.enqueue(.task("T-1"))
        queue.enqueue(.mail("m1"))
        #expect(!queue.isEmpty)
        #expect(queue.takeAll() == [.task("T-1"), .mail("m1")])
        #expect(queue.isEmpty)
        #expect(queue.takeAll().isEmpty)
    }
}

@MainActor
struct SpotlightOpenTests {
    @Test func taskLinkOpensTaskAndKeepsQueryAndChannel() async {
        let (model, _) = testModel(cards: [
            WorkCard(id: "T-1", title: "Задача", column: .new, quadrant: 1),
        ])
        let channel = ChannelText(id: "c1", title: "Чат", text: "Текст")
        model.channelText = channel

        #expect(await model.openSpotlightTarget(.task("T-1")))
        #expect(model.place.cardID == "T-1")
        #expect(model.taskWindowID == "T-1")
        #expect(model.query == "")
        #expect(model.channelText == channel)

        #expect(await model.openSpotlightTarget(.task("missing")) == false)
        #expect(model.place.cardID == "T-1")
    }

    @Test func noteLinkOpensNotesSection() async {
        let (model, _) = testModel()
        let channel = ChannelText(id: "c1", title: "Чат", text: "Текст")
        model.query = "старый запрос"
        model.channelText = channel
        model.notesIndexFileURL = testTempURL(prefix: "spotlight-notes", filename: "notes-index.json")
        model.notesFoldersFileURL = testTempURL(prefix: "spotlight-folders", filename: "notes-folders.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "", account: "", folderName: "Работа",
                title: "План", created: 1, modified: 2, body: "Текст"
            ),
        ]

        #expect(await model.openSpotlightTarget(.note("n1")))
        #expect(model.place.section == .notes)
        #expect(model.notesSelectedID == "n1")
        #expect(model.query == "старый запрос")
        #expect(model.channelText == channel)

        let place = model.place
        #expect(await model.openSpotlightTarget(.note("missing")) == false)
        #expect(model.place == place)
        #expect(model.query == "старый запрос")
        #expect(model.channelText == channel)
    }

    @Test func mailLinkLoadsIndexAndOpensMailSection() async throws {
        let (model, _) = testModel()
        let channel = ChannelText(id: "c1", title: "Чат", text: "Текст")
        model.query = "старый запрос"
        model.channelText = channel
        let file = testTempURL(prefix: "spotlight-mail", filename: "mail-index.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries: [String: MailIndexEntry] = [
            "m1": MailIndexEntry(
                subject: "Договор", sender: "a@b.c", received: 1,
                mailboxID: "box", messageID: "1", body: "Текст"
            ),
        ]
        try JSONEncoder().encode(entries).write(to: file)
        model.mailIndexFileURL = file

        #expect(await model.openSpotlightTarget(.mail("m1")))
        #expect(model.place.section == .mail)
        #expect(await model.openSpotlightTarget(.mail("missing")) == false)
        #expect(model.query == "старый запрос")
        #expect(model.channelText == channel)
    }
}
