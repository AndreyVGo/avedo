import Testing
@testable import DeskCore

private func fixture() -> DeskSnapshot {
    var snapshot = DeskSnapshot.empty
    snapshot.cards = [
        WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1, who: "Иван"),
        WorkCard(id: "T-2", title: "Вторая", column: .work, quadrant: 2),
    ]
    snapshot.tree = [
        TreeNode(id: "root", kind: .project, name: "Проект", children: [
            TreeNode(id: "leaf-1", kind: .task, name: "Лист 1"),
            TreeNode(id: "leaf-2", kind: .task, name: "Лист 2"),
        ]),
    ]
    snapshot.people = [
        Person(id: "p-1", name: "Иван", kind: .employee),
    ]
    snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "T-1")
    snapshot.settings.expanded = ["root"]
    return snapshot
}

@MainActor
struct UndoTests {
    @Test func undoRestoresTheCardAfterAMoveAndCanBeUndoneInOrder() throws {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)
        #expect(!model.canUndo)

        model.move("T-1", to: .done)
        model.setQuadrant("T-1", 3)
        #expect(model.card("T-1")?.column == .done)
        #expect(model.card("T-1")?.quadrant == 3)
        #expect(model.canUndo)

        model.undo()
        #expect(model.card("T-1")?.column == .done)
        #expect(model.card("T-1")?.quadrant == 1)

        model.undo()
        #expect(model.card("T-1")?.column == .new)
        #expect(model.card("T-1")?.quadrant == 1)
        #expect(!model.canUndo)

        model.undo()
        #expect(model.card("T-1")?.column == .new)
    }

    @Test func undoRemovesACreatedTaskAndRestoresADeletedPerson() throws {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)

        let id = try #require(model.createTask(named: "Новая"))
        #expect(model.card(id) != nil)
        model.undo()
        #expect(model.card(id) == nil)

        let cardID = try #require(model.createTask(named: "Карточка", column: .work))
        #expect(model.card(cardID) != nil)
        model.undo()
        #expect(model.card(cardID) == nil)

        model.deletePerson("p-1")
        #expect(model.people.isEmpty)
        model.undo()
        #expect(model.people.map(\.id) == ["p-1"])
        #expect(store.snapshot.people.map(\.id) == ["p-1"])
    }

    @Test func bulkDeleteOfSeveralTasksIsOneUndoStep() throws {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)
        model.show(layout: .tree)
        model.selectOnly("T-1", kind: .card)
        model.toggleScreen("T-2", kind: .card)
        model.requestSelectionDelete()
        model.confirmSelectionDelete()
        #expect(model.card("T-1") == nil)
        #expect(model.card("T-2") == nil)

        model.undo()
        #expect(model.card("T-1") != nil)
        #expect(model.card("T-2") != nil)
        #expect(!model.canUndo)
    }

    @Test func parentChangeIsOneUndoStep() throws {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)
        #expect(model.setTreeParent("T-2", to: "T-1"))
        #expect(model.card("T-2")?.parentID == "T-1")
        model.undo()
        #expect(model.card("T-2")?.parentID == nil)
    }

    @Test func selectionAndSettingsChangesDoNotFillUndo() {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)
        model.show(section: .today)
        model.show(section: .tasks)
        model.showClosed = true
        model.query = "что-то"
        #expect(!model.canUndo)
        model.undo()
        #expect(model.place.section == .tasks)
        #expect(model.card("T-1")?.title == "Первая")
    }
}
