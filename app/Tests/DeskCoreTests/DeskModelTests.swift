import Testing
@testable import DeskCore

@MainActor
struct DeskModelTests {
    @Test func windowStartsOnTodayAndKeepsTheCard() {
        let model = model()
        #expect(model.place.section == .today)
        #expect(model.place.cardID == "T-203")
        #expect(model.selection == .card("T-203"))

        model.show(section: .analytics)
        #expect(model.place.section == .analytics)
        #expect(model.place.cardID == "T-203")
        #expect(model.place.taskLayout == .board)
    }

    @Test func openingReturnedCardFromTodayShowsTheBoard() {
        let model = model()
        model.open("T-203")
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .board)
        #expect(model.place.cardID == "T-203")
    }

    @Test func openingDecisionFromTodayShowsTheTree() {
        let model = model()
        model.open("PRJ-109")
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .tree)
        #expect(model.selection == .decision("PRJ-109"))
    }

    @Test func openingCardOutsideTodayDoesNotChangeSection() {
        let model = model()
        model.show(section: .setup)
        model.open("T-158")
        #expect(model.place.section == .setup)
        #expect(model.place.cardID == "T-158")
    }

    @Test func moveUpdatesTheSameCardForBoardAndMatrix() {
        let model = model()
        model.move("T-203", to: .work)
        model.setQuadrant("T-203", 2)

        let card = model.card("T-203")
        #expect(card?.column == .work)
        #expect(card?.quadrant == 2)
        #expect(model.place.cardID == "T-203")
        #expect(model.boardCards(in: .work).contains { $0.id == "T-203" })
        #expect(model.matrixCards(in: 2).contains { $0.id == "T-203" })
        #expect(!model.waiting.contains { $0.id == "T-203" })
    }

    @Test func closingACardRevealsTheClosedColumn() {
        let model = model()
        #expect(!model.visibleColumns.contains(.done))
        model.move("T-158", to: .done)
        #expect(model.showClosed)
        #expect(model.visibleColumns.contains(.done))
        #expect(model.card("T-158")?.column == .done)
    }

    @Test func answerClearsTheWaitingDecision() {
        let model = model()
        #expect(model.waiting.contains { $0.id == "PRJ-109" })
        model.answer("PRJ-109", "С релиза 1")
        #expect(model.answers["PRJ-109"] == "С релиза 1")
        #expect(!model.waiting.contains { $0.id == "PRJ-109" })
        #expect(model.place.cardID == "PRJ-109")
    }

    @Test func emptyRateAndHoursStayUncalculated() {
        let model = model()
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)

        model.hoursDraft = "10"
        model.clientDraft = "3 500"
        model.internalDraft = "2 000"
        let card = model.place.cardID
        model.applyMoney()

        #expect(digits(model.costLine.value) == "35000")
        #expect(digits(model.marginLine.value) == "15000")
        #expect(model.hoursLine.value == "10 ч")
        #expect(model.place.cardID == card)
    }

    @Test func partialMoneyDoesNotInventASum() {
        let model = model()
        model.hoursDraft = "8"
        model.applyMoney()
        #expect(model.hoursLine.value == "8 ч")
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func searchFiltersTheBoardAndKeepsTheOpenCard() {
        let model = model()
        model.query = "T-200"
        #expect(model.boardCards(in: .new).map(\.id) == ["T-200"])
        #expect(model.place.cardID == "T-203")
    }

    @Test func treeSearchRevealsTheMatchingTask() {
        var snapshot = DeskSnapshot.empty
        snapshot.tree = [
            TreeNode(id: "p", kind: .project, name: "Проект", children: [
                TreeNode(id: "e", kind: .epic, name: "Эпик", children: [
                    TreeNode(id: "t-hit", kind: .task, name: "Нужная задача"),
                    TreeNode(id: "t-miss", kind: .task, name: "Другая задача"),
                ]),
            ]),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .tree, cardID: nil)
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.expanded = []
        model.query = "Нужная"
        #expect(model.treeRows().map(\.id) == ["p", "e", "t-hit"])
    }

    @Test func launchArgumentsSetThePlace() {
        let model = DeskModel.launch(arguments: ["--layout", "matrix", "--card", "T-200", "--section", "setup"])
        #expect(model.place.section == .setup)
        #expect(model.place.taskLayout == .matrix)
        #expect(model.place.cardID == "T-200")
    }

    @Test func changesSurviveANewWindow() {
        let store = TestDeskStore(fixture())
        let model = DeskModel.opening(store: store)
        model.move("T-203", to: .work)
        model.setQuadrant("T-203", 2)
        model.answer("PRJ-109", "С релиза 1")
        model.hoursDraft = "8"
        model.clientDraft = ""
        model.internalDraft = ""
        model.applyMoney()
        model.show(section: .analytics)
        model.showClosed = true

        let again = DeskModel.opening(store: store)
        #expect(again.card("T-203")?.column == .work)
        #expect(again.card("T-203")?.quadrant == 2)
        #expect(again.answers["PRJ-109"] == "С релиза 1")
        #expect(!again.waiting.contains { $0.id == "PRJ-109" })
        #expect(again.hoursLine.value == "8 ч")
        #expect(again.costLine.value == Money.notCalculated)
        #expect(again.marginLine.value == Money.notCalculated)
        #expect(again.place.section == .analytics)
        #expect(again.place.cardID == "PRJ-109")
        #expect(again.showClosed)
        #expect(store.saves > 0)
    }

    @Test func brokenStoreDoesNotInventSampleNumbers() {
        let model = DeskModel.opening(store: TestDeskStore(failing: true))
        #expect(model.cards.isEmpty)
        #expect(model.decisions.isEmpty)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }

    private func model() -> DeskModel {
        DeskModel(snapshot: fixture(), store: nil)
    }

    private func fixture() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-203", title: "Вернувшаяся карточка", column: .back, quadrant: 1, who: "Иван"),
            WorkCard(id: "T-158", title: "Новая карточка", column: .new, quadrant: 1),
            WorkCard(id: "T-202", title: "Третья карточка", column: .new, quadrant: 3),
            WorkCard(id: "T-200", title: "Итоги", column: .new, quadrant: 2),
        ]
        snapshot.decisions = [
            Decision(id: "PRJ-109", group: .manage, kind: "Ответить", title: "Вопрос?", options: ["Да", "Нет"]),
        ]
        snapshot.tree = [
            TreeNode(id: "PRJ-109", kind: .task, name: "Вопрос"),
        ]
        snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "T-203")
        return snapshot
    }

    private func digits(_ text: String) -> String {
        String(text.filter(\.isNumber))
    }
}
