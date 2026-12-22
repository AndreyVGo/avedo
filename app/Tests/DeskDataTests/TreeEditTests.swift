import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct TreeEditTests {
    @Test func createsUnderTheSelectionAndAtTheRoot() throws {
        let (model, folder) = try open(cardID: "root-b")
        defer { try? FileManager.default.removeItem(at: folder) }

        let child = try #require(model.createTask(named: "Новая"))
        #expect(model.node(child)?.kind == .task)
        #expect(model.structuralParent(of: child) == "root-b")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("tasks/\(child).md").path))

        model.clearTreeSelection()
        let root = try #require(model.createTask(named: "В корне"))
        #expect(root != child)
        #expect(model.structuralParent(of: root) == nil)

        let again = reload(folder)
        #expect(again.structuralParent(of: child) == "root-b")
        #expect(again.node(child)?.name == "Новая")
        #expect(again.structuralParent(of: root) == nil)
        #expect(again.node(root)?.kind == .task)
        #expect(again.costLine.value == Money.notCalculated)
        #expect(again.hoursLine.value == Money.notCalculated)
    }

    @Test func blankNameDoesNotWriteTheTree() throws {
        let (model, folder) = try open()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try treeBytes(folder)
        #expect(model.createTask(named: "   ") == nil)
        #expect(model.createTask(named: "") == nil)
        #expect(try treeBytes(folder) == before)
        #expect(ids(in: model.tree) == ids(in: fixture()))
    }

    @Test func renameWritesOnlyTheName() throws {
        let (model, folder) = try open()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try #require(model.node("leaf-a"))
        model.renameNode("leaf-a", to: "  Другое имя  ")
        let again = reload(folder)
        let after = try #require(again.node("leaf-a"))
        #expect(after.name == "Другое имя")
        #expect(after.done == before.done)
        #expect(after.total == before.total)
        #expect(after.flag == before.flag)
        #expect(after.wait == before.wait)
        #expect(after.ago == before.ago)
        #expect(after.kind == before.kind)
    }

    @Test func deleteRemovesALeafAndRefusesAParent() throws {
        let (model, folder) = try open()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try treeBytes(folder)
        #expect(model.deleteNode("root-a") == false)
        #expect(model.treeNote == DeskModel.childrenBeforeDelete)
        #expect(model.node("root-a")?.children.map(\.id) == ["mid-a", "mid-b"])
        #expect(model.deleteNode("mid-b") == false)
        #expect(model.node("leaf-b") != nil)
        #expect(try treeBytes(folder) == before)

        #expect(model.deleteNode("leaf-a"))
        let again = reload(folder)
        #expect(again.node("leaf-a") == nil)
        #expect(again.node("mid-a") != nil)
        #expect(again.node("leaf-b") != nil)
        #expect(again.node("root-a") != nil)
        #expect(again.node("root-b") != nil)
        let text = try String(contentsOf: folder.appendingPathComponent("tree.json"), encoding: .utf8)
        #expect(!text.contains("leaf-a"))
        #expect(text.contains("mid-a"))
        #expect(text.contains("leaf-b"))
    }

    @Test func moveKeepsTheBranchAndThenTheOldParentCanBeDeleted() throws {
        let (model, folder) = try open()
        defer { try? FileManager.default.removeItem(at: folder) }
        let before = try treeBytes(folder)
        let beforeTree = model.tree
        #expect(model.moveNode("root-a", toParent: "leaf-b") == false)
        #expect(model.moveNode("mid-b", toParent: "mid-b") == false)
        #expect(model.tree == beforeTree)
        #expect(try treeBytes(folder) == before)

        #expect(model.moveNode("mid-b", toParent: "root-b"))
        #expect(model.structuralParent(of: "mid-b") == "root-b")
        #expect(model.structuralParent(of: "leaf-b") == "mid-b")
        #expect(model.node("root-a")?.children.map(\.id) == ["mid-a"])
        #expect(model.deleteNode("mid-b") == false)

        #expect(model.moveNode("leaf-b", toParent: nil))
        #expect(model.structuralParent(of: "leaf-b") == nil)
        #expect(model.deleteNode("mid-b"))
        #expect(model.node("leaf-b") != nil)
        #expect(model.node("mid-b") == nil)

        #expect(model.moveNode("mid-a", toParent: nil))
        #expect(model.structuralParent(of: "mid-a") == nil)
        #expect(model.structuralParent(of: "leaf-a") == "mid-a")
        #expect(model.node("root-a")?.children.isEmpty == true)
        #expect(model.deleteNode("root-a"))

        let again = reload(folder)
        #expect(again.node("root-a") == nil)
        #expect(again.node("mid-b") == nil)
        #expect(again.structuralParent(of: "mid-a") == nil)
        #expect(again.structuralParent(of: "leaf-a") == "mid-a")
        #expect(again.structuralParent(of: "leaf-b") == nil)
        #expect(again.node("root-b") != nil)
    }

    private func open(cardID: String? = nil) throws -> (DeskModel, URL) {
        let folder = try makeFolder("desk-tree")
        var snapshot = DeskSnapshot.empty
        snapshot.tree = fixture()
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: cardID)
        try FileDeskStore(directory: folder).save(snapshot)
        return (DeskModel.opening(store: FileDeskStore(directory: folder)), folder)
    }

    private func reload(_ folder: URL) -> DeskModel {
        DeskModel.opening(store: FileDeskStore(directory: folder))
    }

    private func treeBytes(_ folder: URL) throws -> Data {
        try Data(contentsOf: folder.appendingPathComponent("tree.json"))
    }

    private func fixture() -> [TreeNode] {
        let leaf = TreeNode(
            id: "leaf-a",
            kind: .task,
            name: "Лист",
            done: 2,
            total: 5,
            flag: .ask,
            wait: "ждёт вашего ответа",
            ago: "1 дн",
            parent: "mid-a"
        )
        let grandchild = TreeNode(id: "leaf-b", kind: .task, name: "Внук", parent: "mid-b")
        let midB = TreeNode(
            id: "mid-b",
            kind: .feature,
            name: "С внуком",
            done: 1,
            total: 2,
            parent: "root-a",
            children: [grandchild]
        )
        let midA = TreeNode(
            id: "mid-a",
            kind: .feature,
            name: "С листом",
            done: 3,
            total: 4,
            parent: "root-a",
            children: [leaf]
        )
        return [
            TreeNode(id: "root-a", kind: .project, name: "Первый", done: 4, total: 9, children: [midA, midB]),
            TreeNode(id: "root-b", kind: .epic, name: "Второй", done: 0, total: 1),
        ]
    }

    private func ids(in nodes: [TreeNode]) -> Set<String> {
        var set: Set<String> = []
        func walk(_ nodes: [TreeNode]) {
            for node in nodes {
                set.insert(node.id)
                walk(node.children)
            }
        }
        walk(nodes)
        return set
    }
}
