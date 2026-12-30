import Testing
@testable import AvedoCore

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
        model.selectOnly("T-200", kind: .card)
        model.toggleScreen("T-202", kind: .card)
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
        #expect(model.screenSelection.ids == ["T-203", "T-158", "T-202", "T-200", "T-182"])

        let today = AvedoModel(snapshot: fixtureSnapshot(), store: nil)
        today.show(section: .today)
        today.selectAllVisible()
        #expect(today.screenSelection.ids == ["T-203", "T-158", "T-182"])
    }

    @Test func leavingTheScreenDropsTheSetAndANewWindowDoesNotKeepIt() {
        let store = TestAvedoStore(fixtureSnapshot())
        let model = AvedoModel.opening(store: store)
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

        let again = AvedoModel.opening(store: store)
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
        let model = AvedoModel(snapshot: fixtureSnapshot(), store: nil)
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

    @Test func treeSetExpandsOnlyCardsWithChildren() {
        let model = treeModel()
        model.show(layout: .tree)
        model.expanded = []
        model.selectOnly("P-1", kind: .card)
        model.toggleScreen("P-4", kind: .card)
        model.setSelectionExpanded(true)
        #expect(model.expanded.contains("P-1"))
        #expect(!model.expanded.contains("P-4"))
        #expect(model.bulkNote == "Изменено 1. Пропущено 1: нет детей.")
        model.setSelectionExpanded(false)
        #expect(!model.expanded.contains("P-1"))

        model.selectOnly("P-3", kind: .card)
        model.toggleScreen("P-4", kind: .card)
        let before = model.expanded
        model.setSelectionExpanded(false)
        #expect(model.expanded == before)
        #expect(model.bulkNote == "Ничего не изменено. Пропущено 2: нет детей.")
    }

    @Test func treeDeletionKeepsChildrenAsRoots() {
        let (model, store) = treeStore()
        model.selectOnly("P-2", kind: .card)
        model.requestSelectionDelete()
        #expect(model.pendingDeletion == ["P-2"])
        #expect(model.card("P-2") != nil)

        model.cancelSelectionDelete()
        #expect(model.pendingDeletion.isEmpty)
        #expect(model.card("P-2") != nil)

        model.requestSelectionDelete()
        model.confirmSelectionDelete()
        #expect(model.card("P-2") == nil)
        #expect(model.card("P-3")?.parentID == nil)
        #expect(model.card("P-1") != nil)
        #expect(model.screenSelection.isEmpty)
        #expect(!model.screenSelection.contains("P-2"))
        #expect(model.bulkNote == "Изменено 1.")
        #expect(store.snapshot.cards.contains { $0.id == "P-2" } == false)
        #expect(store.snapshot.cards.first { $0.id == "P-3" }?.parentID == nil)
    }

    @Test func treeSelectionMovesAParentAndRefusesItsOwnBranch() {
        let (model, _) = treeStore()
        model.selectOnly("P-2", kind: .card)
        model.moveSelection(toParent: "P-4")
        #expect(model.card("P-2")?.parentID == "P-4")
        #expect(model.bulkNote == "Изменено 1.")
        model.moveSelection(toParent: "P-3")
        #expect(model.card("P-2")?.parentID == "P-4")
        #expect(model.bulkNote == "Ничего не изменено. Пропущено 1: в свою ветку перенести нельзя.")
        model.moveSelection(toParent: nil)
        #expect(model.card("P-2")?.parentID == nil)
        #expect(model.card("P-3")?.parentID == "P-2")
    }

    @Test func parentChoicesSkipTheSelectedBranch() {
        let (model, _) = treeStore()
        model.selectOnly("P-2", kind: .card)
        #expect(model.parentChoices().map(\.id) == ["P-1", "P-4"])
    }

    private func fixtureSnapshot() -> AvedoSnapshot {
        var snapshot = AvedoSnapshot.empty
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

    private func board() -> AvedoModel {
        let model = AvedoModel(snapshot: fixtureSnapshot(), store: nil)
        model.show(layout: .board)
        return model
    }

    private func treeStore() -> (AvedoModel, TestAvedoStore) {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = treeCards()
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        snapshot.settings.expanded = ["P-1", "P-2"]
        let store = TestAvedoStore(snapshot)
        return (AvedoModel.opening(store: store), store)
    }

    private func treeModel() -> AvedoModel {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = treeCards()
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        return AvedoModel(snapshot: snapshot, store: nil)
    }

    private func treeCards() -> [WorkCard] {
        [
            WorkCard(id: "P-1", title: "Первый", column: .new, quadrant: 4),
            WorkCard(id: "P-2", title: "С внуком", column: .new, quadrant: 4, parentID: "P-1"),
            WorkCard(id: "P-3", title: "Внук", column: .new, quadrant: 4, parentID: "P-2"),
            WorkCard(id: "P-4", title: "Второй", column: .new, quadrant: 4),
        ]
    }
}
