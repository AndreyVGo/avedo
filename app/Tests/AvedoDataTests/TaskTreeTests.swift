import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct TaskTreeTests {
    @Test func createsSubtaskUnderTheSelectionAndRootWithoutSelection() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: twoRoots(), selected: "P-1")

        let child = try #require(model.createTask(named: "  Подзадача  "))
        #expect(model.card(child)?.parentID == "P-1")
        #expect(model.card(child)?.title == "Подзадача")
        #expect(model.treeRows().contains { $0.id == child })
        #expect(model.boardCards(in: .new).contains { $0.id == child })
        let text = try read(folder, "tasks/\(child).md")
        #expect(text.contains("parent: P-1"))
        #expect(text.contains("Подзадача"))

        model.clearTreeSelection()
        let root = try #require(model.createTask(named: "В корне"))
        #expect(root != child)
        #expect(model.card(root)?.parentID == nil)
        #expect(try read(folder, "tasks/\(root).md").contains("parent:") == false)

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card(child)?.parentID == "P-1")
        #expect(again.card(root)?.parentID == nil)
    }

    @Test func blankNameCreatesNothing() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: twoRoots(), selected: "P-1")
        let before = try taskFileNames(folder)
        #expect(model.createTask(named: "   ") == nil)
        #expect(model.createTask(named: "") == nil)
        #expect(model.createSubtask(of: "P-1", named: " ") == nil)
        #expect(model.createSubtask(of: "missing", named: "Задача") == nil)
        #expect(try taskFileNames(folder) == before)
        #expect(model.cards.count == 2)
    }

    @Test func subtaskActionCreatesAChildCard() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: twoRoots(), selected: "P-2")

        let child = try #require(model.createSubtask(of: "P-1", named: "Дочерняя"))
        #expect(model.card(child)?.parentID == "P-1")
        #expect(model.place.taskLayout == .tree)

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card(child)?.parentID == "P-1")
        #expect(again.treeRows().contains { $0.id == child })
    }

    @Test func refusesItselfAndItsOwnBranchAsParent() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: chain(), selected: nil)
        let before = try taskFileNames(folder)
        let beforeCards = model.cards

        #expect(model.setTreeParent("P-1", to: "P-1") == false)
        #expect(model.setTreeParent("P-1", to: "P-3") == false)
        #expect(model.setTreeParent("P-2", to: "P-3") == false)
        #expect(model.cards == beforeCards)
        #expect(try taskFileNames(folder) == before)
        #expect(model.treeParent(of: "P-1") == nil)
    }

    @Test func changesParentAndMovesBackToRoot() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: chain(), selected: nil)

        #expect(model.setTreeParent("P-3", to: nil))
        #expect(model.card("P-3")?.parentID == nil)
        #expect(try read(folder, "tasks/P-3.md").contains("parent:") == false)
        #expect(model.treeRows().map(\.id) == ["P-1", "P-3"])

        #expect(model.setTreeParent("P-3", to: "P-2"))
        #expect(model.card("P-3")?.parentID == "P-2")
        #expect(model.expanded.contains("P-2"))
        model.expanded = ["P-1", "P-2"]
        #expect(model.treeRows().map(\.id) == ["P-1", "P-2", "P-3"])

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("P-3")?.parentID == "P-2")
        #expect(again.card("P-2")?.parentID == "P-1")
        #expect(try read(folder, "tasks/P-3.md").contains("parent: P-2"))
    }

    @Test func deletingAParentKeepsItsChildrenAsRoots() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: chain(), selected: nil)

        #expect(model.deleteTask("P-2"))
        #expect(model.card("P-2") == nil)
        #expect(model.card("P-3")?.parentID == nil)
        #expect(model.card("P-1") != nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/P-2.md").path))
        #expect(try read(folder, "tasks/P-3.md").contains("parent:") == false)

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("P-2") == nil)
        #expect(again.card("P-3")?.parentID == nil)
        #expect(again.card("P-1") != nil)
        #expect(again.treeRows().map(\.id) == ["P-1", "P-3"])
    }

    @Test func openingATreeTaskOpensTheTaskWindow() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try open(folder: folder, cards: chain(), selected: nil)

        model.open("P-3")
        #expect(model.taskWindowID == "P-3")
        #expect(model.taskWindowToken == 1)
        #expect(model.place.section == .tasks)
        #expect(model.place.cardID == "P-3")
    }

    @Test func treeRowsFollowCardsDepthExpansionAndQuery() throws {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "P-1", title: "Первый", column: .work, quadrant: 4),
            WorkCard(id: "P-2", title: "Второй", column: .new, quadrant: 4, parentID: "P-1"),
            WorkCard(id: "P-3", title: "Третий", column: .done, quadrant: 4, parentID: "P-2", closed: "2026-12-20"),
            WorkCard(id: "P-4", title: "Отдельный", column: .new, quadrant: 4),
            WorkCard(id: "P-5", title: "Потерянный", column: .new, quadrant: 4, parentID: "gone"),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        let model = AvedoModel(snapshot: snapshot, store: nil)

        #expect(model.treeRows().map(\.id) == ["P-1", "P-4", "P-5"])
        #expect(model.treeRows().map(\.depth) == [0, 0, 0])
        model.expanded = ["P-1"]
        #expect(model.treeRows().map(\.id) == ["P-1", "P-2", "P-4", "P-5"])
        model.expanded = ["P-1", "P-2"]
        #expect(model.treeRows().map(\.id) == ["P-1", "P-2", "P-3", "P-4", "P-5"])
        #expect(model.treeRows().map(\.depth) == [0, 1, 2, 0, 0])
        #expect(model.visibleIDs(of: .card) == ["P-1", "P-2", "P-3", "P-4", "P-5"])

        model.query = "Третий"
        #expect(model.treeRows().map(\.id) == ["P-1", "P-2", "P-3"])
        model.query = ""
        model.expanded = []
        #expect(model.treeRows().map(\.id) == ["P-1", "P-4", "P-5"])
    }

    @Test func olderCardsWithoutParentReadAsRootsAndStayUntouched() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeStore(folder, cards: [
            ("P-1", "Старая карточка"),
            ("P-2", "Ещё старая"),
        ])
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.card("P-1")?.parentID == nil)
        #expect(model.card("P-2")?.parentID == nil)
        #expect(model.treeRows().map(\.id) == ["P-1", "P-2"])

        model.setDescription("P-1", "Описание")
        let text = try read(folder, "tasks/P-1.md")
        #expect(text.contains("parent:") == false)
        #expect(text.contains("Описание"))

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("P-1")?.parentID == nil)
        #expect(again.card("P-1")?.description == "Описание")
    }

    @Test func aCycleFromHandEditedFilesDoesNotHideTasks() {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "P-1", title: "Первый", column: .new, quadrant: 4, parentID: "P-2"),
            WorkCard(id: "P-2", title: "Второй", column: .new, quadrant: 4, parentID: "P-1"),
            WorkCard(id: "P-3", title: "Третий", column: .new, quadrant: 4, parentID: "P-3"),
            WorkCard(id: "P-4", title: "Четвёртый", column: .new, quadrant: 4),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        let model = AvedoModel(snapshot: snapshot, store: nil)
        model.expanded = ["P-1"]

        let rows = model.treeRows()
        #expect(rows.map(\.id) == ["P-3", "P-4", "P-1", "P-2"])
        #expect(rows.map(\.depth) == [0, 0, 0, 1])

        #expect(model.setTreeParent("P-3", to: "P-3") == false)
        #expect(model.setTreeParent("P-4", to: "P-1"))
        let moved = model.treeRows()
        #expect(moved.contains { $0.id == "P-4" && $0.depth == 1 })
    }

    @Test func badParentValueIsReportedInsteadOfSilentlyDropped() throws {
        let folder = try makeFolder("desk-task-tree")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeStore(folder, cards: [(id: "P-1", title: "Старая карточка")])
        let path = folder.appendingPathComponent("tasks/P-1.md")
        let text = try String(contentsOf: path, encoding: .utf8)
        try Data(text.replacingOccurrences(of: "quadrant: 4", with: "quadrant: 4\nparent: плохой id").utf8).write(to: path)

        #expect(throws: AvedoDataError.self) {
            try FileAvedoStore(directory: folder).load()
        }
    }

    // MARK: - Данные

    private func twoRoots() -> [WorkCard] {
        [
            WorkCard(id: "P-1", title: "Первый", column: .new, quadrant: 4),
            WorkCard(id: "P-2", title: "Второй", column: .new, quadrant: 4),
        ]
    }

    private func chain() -> [WorkCard] {
        [
            WorkCard(id: "P-1", title: "Первый", column: .new, quadrant: 4),
            WorkCard(id: "P-2", title: "Второй", column: .new, quadrant: 4, parentID: "P-1"),
            WorkCard(id: "P-3", title: "Третий", column: .new, quadrant: 4, parentID: "P-2"),
        ]
    }

    private func open(folder: URL, cards: [WorkCard], selected: String?) throws -> AvedoModel {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = cards
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: selected)
        try FileAvedoStore(directory: folder).save(snapshot)
        return AvedoModel.opening(store: FileAvedoStore(directory: folder))
    }

    /// Старый стол: карточки без поля `parent`, написанные вручную.
    private func writeStore(_ folder: URL, cards: [(id: String, title: String)]) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder.appendingPathComponent("tasks"), withIntermediateDirectories: true)
        try manager.createDirectory(at: folder.appendingPathComponent("decisions"), withIntermediateDirectories: true)
        let settings = """
        {"cardID":null,"expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"tree"}
        """
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        try Data(#"{"nodes":[]}"#.utf8).write(to: folder.appendingPathComponent("tree.json"))
        for (index, card) in cards.enumerated() {
            let text = """
            ---
            id: \(card.id)
            order: \(index)
            column: new
            quadrant: 4
            ---

            \(card.title)
            """
            try Data(text.utf8).write(to: folder.appendingPathComponent("tasks/\(card.id).md"))
        }
    }

    private func read(_ folder: URL, _ path: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    private func taskFileNames(_ folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("tasks").path).sorted()
    }
}
