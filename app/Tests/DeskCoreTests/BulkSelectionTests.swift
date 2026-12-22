import Testing
@testable import DeskCore

@MainActor
struct BulkSelectionTests {
    @Test func clickCommandAndShiftStayOnOneKind() {
        let model = board()
        model.selectOnly("T-158", kind: .card)
        model.toggleScreen("T-200", kind: .card)
        model.selectOnly("T-203", kind: .card)
        #expect(model.screenSelection.ids == ["T-203"])

        model.selectOnly("T-158", kind: .card)
        model.toggleScreen("T-200", kind: .card)
        #expect(model.screenSelection.ids == ["T-158", "T-200"])
        model.toggleScreen("T-200", kind: .card)
        #expect(model.screenSelection.ids == ["T-158"])
        #expect(model.screenSelection.kind == .card)

        model.selectOnly("T-158", kind: .card)
        model.extendScreen("T-200", kind: .card)
        #expect(model.screenSelection.ids == ["T-158", "T-202", "T-200"])

        model.show(layout: .tree)
        model.selectOnly("desk", kind: .node)
        model.toggleScreen("PRJ-84", kind: .node)
        model.selectOnly("T-203", kind: .card)
        #expect(model.screenSelection.kind == .card)
        #expect(model.screenSelection.ids == ["T-203"])
        #expect(model.place.section == .tasks)
    }

    @Test func selectAllTakesOnlyWhatTheScreenShows() {
        let model = board()
        model.query = "T-200"
        model.selectAllVisible()
        #expect(model.screenSelection.ids == ["T-200"])

        model.query = ""
        model.move("T-158", to: .done)
        model.showClosed = false
        model.selectAllVisible()
        #expect(!model.screenSelection.ids.contains("T-158"))
        #expect(model.screenSelection.ids.contains("T-203"))

        model.show(layout: .tree)
        model.expanded = []
        model.selectAllVisible()
        #expect(model.screenSelection.ids == ["desk"])

        let today = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        today.show(section: .today)
        today.selectAllVisible()
        #expect(today.screenSelection.ids == ["T-203", "T-158", "T-182"])
    }

    @Test func leavingTheScreenDropsTheSetAndANewWindowDoesNotKeepIt() {
        let store = TestDeskStore(fixtureSnapshot())
        let model = DeskModel.opening(store: store)
        model.show(layout: .board)
        model.selectOnly("T-203", kind: .card)
        model.toggleScreen("T-158", kind: .card)
        model.clearScreenSelection()
        #expect(model.screenSelection.isEmpty)

        model.selectOnly("T-203", kind: .card)
        model.toggleScreen("T-158", kind: .card)
        model.show(section: .analytics)
        #expect(model.screenSelection.isEmpty)
        #expect(model.place.cardID == "T-158")

        model.show(section: .tasks)
        model.selectOnly("T-200", kind: .card)
        model.show(layout: .matrix)
        #expect(model.screenSelection.isEmpty)

        let again = DeskModel.opening(store: store)
        #expect(again.screenSelection.isEmpty)
        #expect(again.card("T-203")?.column == .back)
        #expect(again.card("T-158")?.column == .new)
    }

    @Test func movingAndQuadrantTouchOnlyTheVisibleSelection() {
        let model = board()
        model.selectOnly("T-158", kind: .card)
        model.toggleScreen("T-200", kind: .card)
        model.moveSelection(to: .work)
        #expect(model.card("T-158")?.column == .work)
        #expect(model.card("T-200")?.column == .work)
        #expect(model.card("T-203")?.column == .back)
        #expect(model.bulkNote == "Изменено 2.")
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.hoursLine.value == Money.notCalculated)

        model.query = "T-200"
        model.selectAllVisible()
        model.moveSelection(to: .wait)
        #expect(model.card("T-200")?.column == .wait)
        #expect(model.card("T-158")?.column == .work)
        #expect(model.card("T-203")?.column == .back)

        model.query = ""
        model.selectOnly("T-158", kind: .card)
        model.toggleScreen("T-202", kind: .card)
        model.query = "T-202"
        model.setSelectionQuadrant(4)
        #expect(model.card("T-202")?.quadrant == 4)
        #expect(model.card("T-158")?.quadrant == 1)
        #expect(model.card("T-203")?.quadrant == 1)
        #expect(model.bulkNote == "Изменено 1. Пропущено 1: скрыта на экране.")

        model.query = ""
        model.selectOnly("T-203", kind: .card)
        model.toggleScreen("T-182", kind: .card)
        model.setSelectionQuadrant(3)
        #expect(model.card("T-203")?.quadrant == 3)
        #expect(model.card("T-182")?.quadrant == 3)
        #expect(model.card("T-200")?.quadrant == 2)
        #expect(model.bulkNote == "Изменено 2.")
    }

    @Test func openingOneCardDoesNotCarryTheSet() {
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.show(section: .today)
        model.selectOnly("T-203", kind: .card)
        model.toggleScreen("T-182", kind: .card)
        model.open("T-203")
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .board)
        #expect(model.place.cardID == "T-203")
        #expect(model.screenSelection.isEmpty)
        let package = model.placePackage()
        #expect(package?.id == "T-203")
        #expect(package?.json.contains("T-182") == false)
    }

    @Test func treeSetExpandsOnlyNodesWithChildren() {
        let model = board()
        model.show(layout: .tree)
        model.expanded = []
        model.selectOnly("desk", kind: .node)
        model.toggleScreen("PRJ-84", kind: .node)
        model.setSelectionExpanded(true)
        #expect(model.expanded.contains("desk"))
        #expect(!model.expanded.contains("PRJ-84"))
        #expect(model.bulkNote == "Изменено 1. Пропущено 1: нет детей.")
        model.setSelectionExpanded(false)
        #expect(!model.expanded.contains("desk"))

        model.selectOnly("PRJ-84", kind: .node)
        model.toggleScreen("PRJ-85", kind: .node)
        let before = model.expanded
        model.setSelectionExpanded(false)
        #expect(model.expanded == before)
        #expect(model.bulkNote == "Ничего не изменено. Пропущено 2: нет детей.")
    }

    @Test func onePassKeepsAParentEvenWhenItsChildrenAreSelected() {
        let (model, store) = tree()
        let before = model.tree
        model.selectOnly("root-a", kind: .node)
        model.toggleScreen("leaf-a", kind: .node)
        model.toggleScreen("leaf-b", kind: .node)
        model.requestSelectionDelete()
        #expect(model.pendingLeafDeletion == ["leaf-a", "leaf-b"])
        #expect(model.tree == before)

        model.cancelSelectionDelete()
        #expect(model.pendingLeafDeletion.isEmpty)
        #expect(model.node("leaf-a") != nil)
        #expect(model.tree == before)

        model.requestSelectionDelete()
        model.confirmSelectionDelete()
        #expect(model.node("leaf-a") == nil)
        #expect(model.node("leaf-b") == nil)
        #expect(model.node("root-a") != nil)
        #expect(model.node("mid-a") != nil)
        #expect(model.node("mid-b") != nil)
        #expect(model.bulkNote == "Изменено 2. Пропущено 1: \(DeskModel.childrenBeforeDelete).")
        #expect(store.snapshot.tree == model.tree)
        #expect(model.costLine.value == Money.notCalculated)

        let (parents, _) = tree()
        parents.selectOnly("root-a", kind: .node)
        parents.toggleScreen("mid-a", kind: .node)
        let kept = parents.tree
        parents.requestSelectionDelete()
        #expect(parents.pendingLeafDeletion.isEmpty)
        #expect(parents.tree == kept)
        #expect(parents.bulkNote == "Ничего не изменено. Пропущено 2: \(DeskModel.childrenBeforeDelete).")
    }

    @Test func parentMoveSkipsANodeSentIntoItsDescendant() {
        let (moved, _) = tree()
        moved.selectOnly("mid-b", kind: .node)
        moved.moveSelection(toParent: "root-b")
        #expect(moved.structuralParent(of: "mid-b") == "root-b")
        #expect(moved.structuralParent(of: "leaf-b") == "mid-b")
        #expect(moved.bulkNote == "Изменено 1.")

        let (model, _) = tree()
        model.selectOnly("root-a", kind: .node)
        model.toggleScreen("root-b", kind: .node)
        model.moveSelection(toParent: "leaf-b")
        #expect(model.structuralParent(of: "root-a") == nil)
        #expect(model.structuralParent(of: "root-b") == "leaf-b")
        #expect(model.structuralParent(of: "mid-b") == "root-a")
        #expect(model.structuralParent(of: "leaf-b") == "mid-b")
        #expect(model.bulkNote == "Изменено 1. Пропущено 1: в своего потомка узел не переносится.")
    }

    private func fixtureSnapshot() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-203", title: "Вернувшаяся", column: .back, quadrant: 1),
            WorkCard(id: "T-158", title: "Новая", column: .new, quadrant: 1),
            WorkCard(id: "T-202", title: "Третья", column: .new, quadrant: 3),
            WorkCard(id: "T-200", title: "Вторая", column: .new, quadrant: 2),
            WorkCard(id: "T-182", title: "Четвёртая", column: .back, quadrant: 4),
        ]
        snapshot.tree = [
            TreeNode(id: "desk", kind: .project, name: "Проект", children: [
                TreeNode(id: "PRJ-84", kind: .epic, name: "Эпик первый"),
                TreeNode(id: "PRJ-85", kind: .epic, name: "Эпик второй"),
            ]),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "T-203")
        return snapshot
    }

    private func board() -> DeskModel {
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.show(layout: .board)
        return model
    }

    private func tree() -> (DeskModel, TestDeskStore) {
        var snapshot = DeskSnapshot.empty
        snapshot.tree = fixture()
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        snapshot.settings.expanded = ["root-a", "mid-a", "mid-b"]
        let store = TestDeskStore(snapshot)
        return (DeskModel.opening(store: store), store)
    }

    private func fixture() -> [TreeNode] {
        let leaf = TreeNode(id: "leaf-a", kind: .task, name: "Лист", parent: "mid-a")
        let grandchild = TreeNode(id: "leaf-b", kind: .task, name: "Внук", parent: "mid-b")
        let midB = TreeNode(id: "mid-b", kind: .feature, name: "С внуком", parent: "root-a", children: [grandchild])
        let midA = TreeNode(id: "mid-a", kind: .feature, name: "С листом", parent: "root-a", children: [leaf])
        return [
            TreeNode(id: "root-a", kind: .project, name: "Первый", children: [midA, midB]),
            TreeNode(id: "root-b", kind: .epic, name: "Второй"),
        ]
    }
}
