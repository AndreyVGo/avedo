import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct TriageStoreTests {
    @Test func fieldIsWrittenOnlyForTriagedCards() throws {
        let folder = try makeFolder("desk-triage")
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Из напоминаний", column: .new, quadrant: 4, needsTriage: true),
            WorkCard(id: "T-2", title: "Своя задача", column: .work, quadrant: 2),
        ]
        try FileAvedoStore(directory: folder).save(snapshot)

        let triaged = try read(folder, "tasks/T-1.md")
        #expect(triaged.contains("needsTriage: true"))
        let own = try read(folder, "tasks/T-2.md")
        #expect(own.contains("needsTriage") == false)

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.first { $0.id == "T-1" }?.needsTriage == true)
        #expect(loaded.cards.first { $0.id == "T-2" }?.needsTriage == false)
    }

    @Test func olderCardsWithoutFieldReadAsNotTriaged() throws {
        let folder = try makeFolder("desk-triage")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeStore(folder, cards: [
            (id: "P-1", title: "Старая карточка", triage: false),
            (id: "P-2", title: "Ещё старая", triage: false),
        ])
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.card("P-1")?.needsTriage == false)
        #expect(model.card("P-2")?.needsTriage == false)
        #expect(model.triageCards().isEmpty)
        #expect(model.triageCount == 0)

        model.setDescription("P-1", "Описание")
        let text = try read(folder, "tasks/P-1.md")
        #expect(text.contains("needsTriage") == false)
        #expect(text.contains("Описание"))

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("P-1")?.needsTriage == false)
    }

    @Test func triagedCardKeepsMarkAfterReopen() throws {
        let folder = try makeFolder("desk-triage")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeStore(folder, cards: [
            (id: "P-1", title: "Из напоминаний", triage: true),
        ])
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.card("P-1")?.needsTriage == true)
        #expect(model.triageCount == 1)

        model.setWho("P-1", "Иван")
        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("P-1")?.needsTriage == true)
        #expect(again.card("P-1")?.who == "Иван")
    }

    @Test func brokenFieldIsAReadError() throws {
        let folder = try makeFolder("desk-triage")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeStore(folder, cards: [
            (id: "P-1", title: "Странная пометка", triage: true),
        ])
        let url = folder.appendingPathComponent("tasks/P-1.md")
        let original = try read(folder, "tasks/P-1.md")
        let broken = original.replacingOccurrences(of: "needsTriage: true", with: "needsTriage: может")
        try Data(broken.utf8).write(to: url)
        let before = try Data(contentsOf: url)

        #expect(throws: AvedoDataError.self) {
            _ = try FileAvedoStore(directory: folder).load()
        }
        let opened = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(opened.cards.isEmpty)
        #expect(opened.storageNote?.contains("не прочитаны") == true)
        #expect(try Data(contentsOf: url) == before)
    }

    /// Старый стол: карточки без поля `needsTriage`, написанные вручную.
    private func writeStore(
        _ folder: URL,
        cards: [(id: String, title: String, triage: Bool)]
    ) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder.appendingPathComponent("tasks"), withIntermediateDirectories: true)
        try manager.createDirectory(at: folder.appendingPathComponent("decisions"), withIntermediateDirectories: true)
        let settings = """
        {"cardID":null,"expanded":[],"section":"triage","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"tree"}
        """
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        try Data(#"{"nodes":[]}"#.utf8).write(to: folder.appendingPathComponent("tree.json"))
        for (index, card) in cards.enumerated() {
            let mark = card.triage ? "needsTriage: true\n" : ""
            let text = """
            ---
            id: \(card.id)
            order: \(index)
            column: new
            quadrant: 4
            \(mark)---

            \(card.title)
            """
            try Data(text.utf8).write(to: folder.appendingPathComponent("tasks/\(card.id).md"))
        }
    }

    private func read(_ folder: URL, _ path: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }
}
