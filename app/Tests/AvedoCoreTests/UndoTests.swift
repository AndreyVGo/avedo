import Foundation
import Testing
@testable import AvedoCore

private func fixture() -> AvedoSnapshot {
    var snapshot = AvedoSnapshot.empty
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
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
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
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)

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
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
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
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        #expect(model.setTreeParent("T-2", to: "T-1"))
        #expect(model.card("T-2")?.parentID == "T-1")
        model.undo()
        #expect(model.card("T-2")?.parentID == nil)
    }

    @Test func selectionAndSettingsChangesDoNotFillUndo() {
        let store = TestAvedoStore(fixture())
        let model = AvedoModel.opening(store: store)
        model.show(section: .today)
        model.show(section: .tasks)
        model.showClosed = true
        model.query = "что-то"
        #expect(!model.canUndo)
        model.undo()
        #expect(model.place.section == .tasks)
        #expect(model.card("T-1")?.title == "Первая")
    }

    // MARK: - Схлопывание автосохранения

    private func autosaveFixture() -> AvedoSnapshot {
        var snapshot = fixture()
        snapshot.companies = [Company(id: "c-1", name: "Ромашка", kind: .vendor)]
        snapshot.contracts = [ContractNode(id: "pr-1", kind: .contract, title: "Проект")]
        return snapshot
    }

    @Test func autosaveSeriesOfSamePersonIsOneUndoStep() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 1_000)
        model.undoNow = { now }

        model.updatePerson("p-1", name: "Иван", kind: .employee, email: nil, phone: nil, note: nil)
        // значение совпадает с исходным — записи нет; меняем на другое
        now = now.addingTimeInterval(0.5)
        model.updatePerson("p-1", name: "Иван А.", kind: .employee, email: nil, phone: nil, note: "раз")
        now = now.addingTimeInterval(0.5)
        model.updatePerson("p-1", name: "Иван А.", kind: .employee, email: nil, phone: nil, note: "два")
        now = now.addingTimeInterval(0.5)
        model.updatePerson("p-1", name: "Иван А.", kind: .employee, email: nil, phone: nil, note: "три")

        #expect(model.people.first?.note == "три")
        #expect(model.undoStack.count == 1)

        model.undo()
        #expect(model.people.first?.name == "Иван")
        #expect(model.people.first?.note == nil)
        #expect(!model.canUndo)
    }

    @Test func differentEntitiesAndLongPauseGiveSeparateUndoSteps() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 2_000)
        model.undoNow = { now }
        let originalPerson = model.people.first?.name
        let originalCompany = model.companies.first?.name

        model.updatePerson("p-1", name: "Пётр", kind: .employee, email: nil, phone: nil, note: nil)
        now = now.addingTimeInterval(0.4)
        model.updateCompany("c-1", name: "Лютик", kind: .vendor, email: nil, phone: nil, note: nil)
        now = now.addingTimeInterval(0.4)
        model.updateContract("pr-1", title: "Другой проект", participants: [])
        #expect(model.undoStack.count == 3)

        model.undo()
        #expect(model.contractCard("pr-1")?.title == "Проект")
        model.undo()
        #expect(model.company("c-1")?.name == originalCompany)
        model.undo()
        #expect(model.people.first?.name == originalPerson)
        #expect(!model.canUndo)
    }

    @Test func pauseLongerThanWindowStartsNewUndoStep() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 3_000)
        model.undoNow = { now }
        let original = model.people.first?.name

        model.updatePerson("p-1", name: "Первый", kind: .employee, email: nil, phone: nil, note: nil)
        now = now.addingTimeInterval(3.0)
        model.updatePerson("p-1", name: "Второй", kind: .employee, email: nil, phone: nil, note: nil)
        #expect(model.undoStack.count == 2)

        model.undo()
        #expect(model.people.first?.name == "Первый")
        model.undo()
        #expect(model.people.first?.name == original)
    }

    @Test func manualActionBreaksTheAutosaveSeries() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 4_000)
        model.undoNow = { now }

        model.updatePerson("p-1", name: "Первый", kind: .employee, email: nil, phone: nil, note: nil)
        now = now.addingTimeInterval(0.3)
        model.move("T-1", to: .done)
        now = now.addingTimeInterval(0.3)
        model.updatePerson("p-1", name: "Второй", kind: .employee, email: nil, phone: nil, note: nil)
        #expect(model.undoStack.count == 3)

        model.undo()
        #expect(model.people.first?.name == "Первый")
        model.undo()
        #expect(model.card("T-1")?.column == .new)
        model.undo()
        #expect(model.people.first?.name == "Иван")
    }

    @Test func formUndoAndGlobalUndoWorkTogether() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 5_000)
        model.undoNow = { now }

        model.updatePerson("p-1", name: "Первый", kind: .employee, email: nil, phone: nil, note: nil)
        now = now.addingTimeInterval(0.4)
        let before = model.people.first!
        model.updatePerson("p-1", name: "Второй", kind: .employee, email: nil, phone: nil, note: nil)
        let after = model.people.first!
        let snapshot = AvedoAutosaveSnapshot(before: before, after: after)
        // Кнопка формы отменяет последнюю запись, не добавляя шаг в ⌘Z.
        let restored = snapshot.undo(current: model.people.first) { saved in
            model.updatePerson(
                saved.id,
                name: saved.name,
                kind: saved.kind,
                email: saved.email,
                phone: saved.phone,
                note: saved.note,
                companyID: saved.companyID
            )
        }
        #expect(restored)
        #expect(model.people.first?.name == "Первый")
        model.undo()
        #expect(model.people.first?.name == "Иван")
    }

    @Test func undoStackIsBoundedForBothLongSeriesAndManualActions() {
        let store = TestAvedoStore(autosaveFixture())
        let model = AvedoModel.opening(store: store)
        var now = Date(timeIntervalSince1970: 6_000)
        model.undoNow = { now }

        for index in 0 ..< 100 {
            now = now.addingTimeInterval(0.2)
            model.updatePerson(
                "p-1",
                name: "Имя \\(index)",
                kind: .employee,
                email: nil,
                phone: nil,
                note: nil
            )
        }
        #expect(model.undoStack.count == 1)

        for index in 0 ..< 60 {
            now = now.addingTimeInterval(0.2)
            let column: WorkColumn = index % 2 == 0 ? .done : .new
            model.move("T-1", to: column)
        }
        #expect(model.undoStack.count == 50)
    }
}