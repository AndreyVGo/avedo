import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct TreeMigrationTests {
    @Test func movesNodesIntoNestedCardsAndKeepsTheOldFile() throws {
        let folder = try makeFolder("desk-tree-migration")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeLegacyStore(folder)
        let treeBefore = try Data(contentsOf: folder.appendingPathComponent("tree.json"))

        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))

        let root = try #require(model.card("tree-n-root"))
        #expect(root.title == "Проект")
        #expect(root.parentID == nil)
        #expect(root.column == .work)
        let child = try #require(model.card("tree-n-child"))
        #expect(child.title == "Задача")
        #expect(child.parentID == "tree-n-root")
        #expect(child.column == .wait)
        let done = try #require(model.card("tree-n-done"))
        #expect(done.parentID == "tree-n-root")
        #expect(done.column == .done)
        #expect(model.card("tree-n-quiet")?.column == .new)
        #expect(model.card("tree-n-quiet")?.parentID == "tree-n-child")

        #expect(model.expanded == ["tree-n-root"])
        #expect(model.legacyTreeMigrated)

        // Старый файл не удалён и не перезаписан.
        #expect(try Data(contentsOf: folder.appendingPathComponent("tree.json")) == treeBefore)
        let settingsData = try Data(contentsOf: folder.appendingPathComponent("settings.json"))
        let settings = try #require(try JSONSerialization.jsonObject(with: settingsData) as? [String: Any])
        #expect(settings["legacyTreeMigrated"] as? Bool == true)

        // Карточки записаны в файлы задач с полем `parent:`.
        let file = try String(contentsOf: folder.appendingPathComponent("tasks/tree-n-child.md"), encoding: .utf8)
        #expect(file.contains("parent: tree-n-root"))
        #expect(file.contains("column: wait"))
        #expect(file.contains("Задача"))

        // Порядок и вложенность в дереве: корень раскрыт.
        #expect(model.treeRows().map(\.id) == ["tree-n-root", "tree-n-child", "tree-n-done"])
    }

    @Test func secondLaunchDoesNotDuplicateCards() throws {
        let folder = try makeFolder("desk-tree-migration")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeLegacyStore(folder)

        let first = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        let count = first.cards.count
        #expect(count == 4)

        let second = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(second.cards.count == count)
        #expect(second.cards.filter { $0.id == "tree-n-root" }.count == 1)
        #expect(second.card("tree-n-child")?.parentID == "tree-n-root")
    }

    @Test func deletedMigratedTaskIsNotBroughtBack() throws {
        let folder = try makeFolder("desk-tree-migration")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeLegacyStore(folder)

        let treeBefore = try Data(contentsOf: folder.appendingPathComponent("tree.json"))
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.deleteTask("tree-n-child"))
        #expect(model.card("tree-n-done")?.parentID == "tree-n-root")
        #expect(try Data(contentsOf: folder.appendingPathComponent("tree.json")) == treeBefore)

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("tree-n-child") == nil)
        #expect(again.cards.count == 3)
    }

    @Test func emptyTreeOnlyRemembersThatMigrationRan() throws {
        let folder = try makeFolder("desk-tree-migration")
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [WorkCard(id: "P-1", title: "Своя", column: .new, quadrant: 4)]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        try FileAvedoStore(directory: folder).save(snapshot)

        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.map(\.id) == ["P-1"])
        #expect(model.legacyTreeMigrated)
    }

    @Test func legacyCardsAndNodesLiveTogether() throws {
        let folder = try makeFolder("desk-tree-migration")
        defer { try? FileManager.default.removeItem(at: folder) }
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "P-1", title: "Своя карточка", column: .back, quadrant: 1),
        ]
        snapshot.tree = [
            TreeNode(id: "n-old", kind: .task, name: "Старый узел"),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: "P-1")
        try FileAvedoStore(directory: folder).save(snapshot)
        let treeBefore = try Data(contentsOf: folder.appendingPathComponent("tree.json"))

        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.card("P-1")?.column == .back)
        #expect(model.card("tree-n-old")?.title == "Старый узел")
        #expect(model.card("tree-n-old")?.parentID == nil)
        #expect(model.place.cardID == "P-1")
        #expect(model.node("n-old")?.name == "Старый узел")
        #expect(try Data(contentsOf: folder.appendingPathComponent("tree.json")) == treeBefore)
    }

    // MARK: - Данные

    private func writeLegacyStore(_ folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder.appendingPathComponent("tasks"), withIntermediateDirectories: true)
        try manager.createDirectory(at: folder.appendingPathComponent("decisions"), withIntermediateDirectories: true)
        let settings = """
        {"cardID":null,"expanded":["n-root"],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"tree"}
        """
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        let tree = """
        {
          "nodes" : [
            {
              "children" : [
                {
                  "children" : [
                    { "done" : 0, "id" : "n-quiet", "kind" : "task", "name" : "Тихая", "parent" : "n-child", "total" : 0 }
                  ],
                  "done" : 1,
                  "id" : "n-child",
                  "kind" : "task",
                  "name" : "Задача",
                  "parent" : "n-root",
                  "total" : 2,
                  "wait" : "ждёт ответа"
                },
                {
                  "done" : 2,
                  "id" : "n-done",
                  "kind" : "feature",
                  "name" : "Готово",
                  "parent" : "n-root",
                  "total" : 2
                }
              ],
              "done" : 3,
              "id" : "n-root",
              "kind" : "project",
              "name" : "Проект",
              "total" : 9
            }
          ]
        }
        """
        try Data(tree.utf8).write(to: folder.appendingPathComponent("tree.json"))
    }
}
