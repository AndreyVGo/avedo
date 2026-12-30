import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct TaskWindowTests {
    @Test func temporaryCardOpensItsWindowAndKeepsDescriptionAndBranches() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.taskWindowToken == 0)
        #expect(model.taskWindowID == nil)
        #expect(model.card("T-9")?.title == "Временная")

        model.open("T-9")
        #expect(model.taskWindowID == "T-9")
        #expect(model.taskWindowToken == 1)
        #expect(model.card("T-9")?.title == "Временная")

        model.open("PRJ-1")
        #expect(model.taskWindowID == "T-9")
        #expect(model.taskWindowToken == 1)

        model.setDescription("T-9", "Первое описание")
        var again = reopen(folder)
        #expect(again.taskWindowToken == 0)
        #expect(again.card("T-9")?.description == "Первое описание")
        #expect(again.card("T-9")?.title == "Временная")

        again.setDescription("T-9", "Второе описание")
        again = reopen(folder)
        #expect(again.card("T-9")?.description == "Второе описание")

        again.setDescription("T-9", "   ")
        again = reopen(folder)
        #expect(again.card("T-9")?.description == "")
        #expect(again.card("T-9")?.title == "Временная")
        let cleared = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        #expect(cleared.contains("Временная"))
        #expect(!cleared.contains("Второе"))
        #expect(!cleared.contains("Первое"))

        again.addBranch("T-9", kind: .customer, name: "Ромашка")
        again.addBranch("T-9", kind: .contract, name: "Д-12")
        again.addBranch("T-9", kind: .project, name: "Демо")
        again.addBranch("T-9", kind: .custom, name: "Склад")
        again.addBranch("T-9", kind: .custom, name: "  ")
        again = reopen(folder)
        let branches = try #require(again.card("T-9")?.branches)
        #expect(branches.map(\.kind) == [.customer, .contract, .project, .custom])
        #expect(branches.map(\.name) == ["Ромашка", "Д-12", "Демо", "Склад"])
        #expect(branches.map(\.line) == ["Заказчик: Ромашка", "Договор: Д-12", "Проект: Демо", "Склад"])

        again.removeBranch("T-9", at: 1)
        again = reopen(folder)
        #expect(again.card("T-9")?.branches.map(\.name) == ["Ромашка", "Демо", "Склад"])

        again.move("T-9", to: .work)
        again = reopen(folder)
        #expect(again.card("T-9")?.column == .work)
        #expect(again.card("T-9")?.title == "Временная")
        #expect(again.card("T-9")?.description == "")
        #expect(again.card("T-9")?.branches.map(\.name) == ["Ромашка", "Демо", "Склад"])
    }

    @Test func launchWithACardDoesNotRequestTheTaskWindow() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let model = AvedoModel.opening(
            store: FileAvedoStore(directory: folder),
            arguments: ["--card", "T-9"]
        )
        #expect(model.place.cardID == "T-9")
        #expect(model.taskWindowToken == 0)
        #expect(model.taskWindowID == nil)
    }

    @Test func unknownBranchRejectsTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "branches:\n  - lane: Склад\n")
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("неизвестная ветка") == true)
    }

    @Test func commentFeedRoundTripsAndKeepsLegacyCount() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "comments: 2\n")
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.card("T-9")?.comments == 2)
        #expect(model.card("T-9")?.commentEntries.isEmpty == true)

        let firstDate = Date(timeIntervalSince1970: 1_000)
        #expect(model.addTaskComment("T-9", text: "  Привет  ", author: "Анна", date: firstDate))
        #expect(model.card("T-9")?.comments == 3)
        let first = try #require(model.card("T-9")?.commentEntries.first)
        #expect(first.author == "Анна")
        #expect(first.text == "Привет")
        #expect(first.createdAt == 1_000)

        #expect(model.addTaskComment("T-9", text: "Ответ"))
        #expect(model.card("T-9")?.comments == 4)
        #expect(model.card("T-9")?.commentEntries.last?.author == "Вы")
        #expect(!model.addTaskComment("T-9", text: "   "))
        #expect(!model.addTaskComment("T-9", text: String(repeating: "а", count: TaskLimits.commentMaxLength + 1)))

        let file = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        #expect(file.contains("commentEntries:"))
        model.undo()
        #expect(model.card("T-9")?.commentEntries.count == 1)
        #expect(model.card("T-9")?.comments == 3)
        #expect(model.addTaskComment("T-9", text: "Ответ"))
        let again = reopen(folder)
        #expect(again.card("T-9")?.comments == 4)
        #expect(again.card("T-9")?.commentEntries.map(\.text) == ["Привет", "Ответ"])
        #expect(again.card("T-9")?.commentEntries.map(\.author) == ["Анна", "Вы"])
    }

    @Test func legacyTaskFileWithoutCommentsKeepsExactBytes() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "comments: 2\n")
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards[0].comments == 2)
        #expect(loaded.cards[0].commentEntries.isEmpty)
        try FileAvedoStore(directory: folder).save(loaded)
        let saved = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        let expected = """
        ---
        id: T-9
        order: 0
        column: new
        quadrant: 1
        comments: 2
        ---

        Временная

        """
        #expect(saved == expected)
        #expect(!saved.contains("commentEntries"))
    }

    @Test func malformedCommentEntriesRejectsTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "commentEntries: \"не json\"\n")
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("commentEntries") == true)
    }

    private func reopen(_ folder: URL) -> AvedoModel {
        AvedoModel.opening(store: FileAvedoStore(directory: folder))
    }
}
