import Foundation
import Testing
@testable import AvedoCore

struct GlobalSearchLexiconTests {
    private func summary(
        id: String,
        title: String,
        folder: String = "Работа",
        modified: Double
    ) -> AvedoNoteSummary {
        AvedoNoteSummary(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: folder,
            title: title,
            created: 1,
            modified: modified,
            protected: false
        )
    }

    private func entry(
        id: String,
        title: String,
        folder: String = "Работа",
        body: String,
        modified: Double
    ) -> NotesIndexEntry {
        NotesIndexEntry(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: folder,
            title: title,
            created: 1,
            modified: modified,
            body: body
        )
    }

    private func mail(
        subject: String,
        sender: String = "a@b.c",
        body: String = "",
        received: Double
    ) -> MailIndexEntry {
        MailIndexEntry(
            subject: subject,
            sender: sender,
            received: received,
            mailboxID: "box",
            messageID: "1",
            body: body
        )
    }

    @Test func notesUsePictureIndexAndSortByModified() {
        let picture = [summary(id: "n1", title: "План", modified: 5)]
        let entries = [
            "n1": entry(id: "n1", title: "План", body: "без совпадений", modified: 5),
            "n2": entry(id: "n2", title: "Другое", body: "текст про план", modified: 10),
            "n3": entry(id: "n3", title: "План на неделю", body: "", modified: 1),
        ]

        let hits = GlobalSearchLexicon.noteHits(
            picture: picture,
            entries: entries,
            query: "план",
            limit: 8
        )
        #expect(hits.map(\.sourceID) == ["n2", "n1", "n3"])
        #expect(hits.first?.excerpt.contains("план") == true)
    }

    @Test func notesEmptyQueryAndLimit() {
        let entries = [
            "n1": entry(id: "n1", title: "Первая", body: "", modified: 5),
            "n2": entry(id: "n2", title: "Вторая", body: "", modified: 10),
            "n3": entry(id: "n3", title: "Третья", body: "", modified: 1),
        ]
        let hits = GlobalSearchLexicon.noteHits(
            picture: [],
            entries: entries,
            query: "  ",
            limit: 2
        )
        #expect(hits.map(\.sourceID) == ["n2", "n1"])
    }

    @Test func mailMatchesSubjectSenderAndBodyInReceivedOrder() {
        let entries = [
            "m1": mail(subject: "Договор", received: 10),
            "m2": mail(subject: "Другое", sender: "ivan@example.com", received: 30),
            "m3": mail(subject: "Третье", body: "текст договора", received: 20),
            "m4": mail(subject: "Без совпадений", received: 40),
        ]

        let hits = GlobalSearchLexicon.mailHits(
            entries: entries,
            legacySemanticIDs: [],
            query: "договор",
            limit: 8
        )
        #expect(hits.map(\.sourceID) == ["m3", "m1"])
        #expect(hits.first?.title == "Третье")
        #expect(hits.first?.excerpt.contains("договор") == true)
    }

    @Test func mailAppendsLegacySemanticRowsWithoutDuplicates() {
        let entries = [
            "m1": mail(subject: "Договор", received: 10),
            "m2": mail(subject: "Другое", sender: "ivan@example.com", received: 30),
        ]
        let hits = GlobalSearchLexicon.mailHits(
            entries: entries,
            legacySemanticIDs: ["m2", "m1"],
            query: "договор",
            limit: 8
        )
        #expect(hits.map(\.sourceID) == ["m1", "m2"])
    }

    @Test func mailEmptyQueryAndLimit() {
        let entries = [
            "m1": mail(subject: "Договор", received: 10),
            "m2": mail(subject: "Договор второй", received: 20),
            "m3": mail(subject: "Договор третий", received: 30),
        ]
        #expect(GlobalSearchLexicon.mailHits(entries: entries, legacySemanticIDs: [], query: "", limit: 8).isEmpty)
        #expect(
            GlobalSearchLexicon.mailHits(entries: entries, legacySemanticIDs: [], query: "договор", limit: 2)
                .map(\.sourceID) == ["m3", "m2"]
        )
    }

    @Test func tasksAndDecisionsSearchFieldsAndLimits() {
        let cards = [
            WorkCard(
                id: "T-1",
                title: "Без совпадений",
                column: .new,
                quadrant: 1,
                description: "договор подписан"
            ),
            WorkCard(
                id: "T-2",
                title: "Договор",
                column: .new,
                quadrant: 1
            ),
            WorkCard(
                id: "T-3",
                title: "Ветка",
                column: .new,
                quadrant: 1,
                branches: [TaskBranch(kind: .custom, name: "договор")]
            ),
        ]
        let tasks = GlobalSearchLexicon.taskHits(cards: cards, needle: "договор", limit: 2)
        #expect(tasks.map(\.sourceID) == ["T-2", "T-1"])

        let decisions = [
            Decision(id: "D-1", group: .manage, kind: "Выбрать", title: "Договор или приложение", options: ["Договор"]),
            Decision(id: "D-2", group: .manage, kind: "Ждать", title: "Без совпадений", options: []),
        ]
        let decisionHits = GlobalSearchLexicon.decisionHits(decisions: decisions, needle: "договор", limit: 8)
        #expect(decisionHits.map(\.sourceID) == ["D-1"])
    }
}
