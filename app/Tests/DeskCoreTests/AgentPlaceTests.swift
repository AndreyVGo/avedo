import Foundation
import Testing
@testable import DeskCore

@MainActor
struct AgentPlaceTests {
    @Test func returnedCardUsesTheTaskForm() {
        let model = makeModel(cardID: "C-1")
        model.show(section: .tasks)
        let package = model.placePackage()
        #expect(package?.place == "task")
        #expect(package?.id == "C-1")
        #expect(package?.title == "Вернувшаяся карточка")
        #expect(package?.status == "ждут вас")
        #expect(package?.allowed == AgentCopy.taskAllowed)
        #expect(package?.onScreen == ["Вернулись", "Важно и срочно", "Иван"])
        #expect(package?.json.contains("ждут вас") == true)
    }

    @Test func anotherColumnUsesItsTitleAsStatus() {
        let model = makeModel(cardID: "C-2")
        model.show(section: .tasks)
        model.move("C-2", to: .work)
        let package = model.placePackage()
        #expect(package?.id == "C-2")
        #expect(package?.status == "В работе")
        #expect(package?.onScreen == ["В работе", "Важно и срочно", "Иван"])
    }

    @Test func openDecisionUsesTheTaskForm() {
        let model = makeModel(cardID: "C-1")
        model.open("D-1")
        let package = model.placePackage()
        #expect(model.place.section == .tasks)
        #expect(package?.place == "task")
        #expect(package?.id == "D-1")
        #expect(package?.title == "Вопрос?")
        #expect(package?.status == "ждут вас")
        #expect(package?.allowed == AgentCopy.taskAllowed)
        #expect(package?.onScreen == ["Ответить", "нужен ваш выбор"])
    }

    @Test func answeredDecisionSaysResolved() {
        let model = makeModel(cardID: "C-1")
        model.open("D-1")
        model.answer("D-1", "Да")
        let package = model.placePackage()
        #expect(package?.status == "решено")
        #expect(package?.onScreen == ["Ответить", "что уже решено"])
    }

    @Test func blockedDecisionNamesTheEmptyBalance() {
        let model = makeModel(cardID: "C-1")
        model.show(section: .tasks)
        model.open("D-2")
        let package = model.placePackage()
        #expect(package?.status == "ждут вас")
        #expect(package?.onScreen == ["Деньги", "нет денег у провайдера"])
    }

    @Test func emptyAnalyticsOmitsNumbersAndTheRememberedCard() {
        let model = makeModel(cardID: "C-1")
        model.show(section: .analytics)
        let package = model.placePackage()
        #expect(model.place.cardID == "C-1")
        #expect(package?.place == "analytics")
        #expect(package?.id == nil)
        #expect(package?.onScreen == ["часы пустые", "ставка пустая", "сумма не рассчитана"])
        #expect(package?.allowed == AgentCopy.analyticsAllowed)
        let json = package?.json ?? ""
        #expect(!json.contains("\"id\""))
        #expect(!json.contains("C-1"))
        #expect(model.costLine.value == Money.notCalculated)
    }

    @Test func calculatedAnalyticsDoesNotPutNumbersInThePackage() {
        let model = makeModel(cardID: "C-1")
        model.hoursDraft = "8"
        model.clientDraft = "3500"
        model.internalDraft = "1000"
        model.applyMoney()
        model.show(section: .analytics)
        let package = model.placePackage()
        #expect(package?.onScreen == ["часы вписаны", "ставка вписана", "сумма рассчитана"])
        let json = package?.json ?? ""
        let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] ?? [:]
        #expect(Set(object.keys) == ["place", "onScreen", "allowed"])
        #expect(model.costLine.value != Money.notCalculated)
    }

    @Test func missingPlaceAndForeignNodeDoNotMakeAPackage() {
        let model = makeModel(cardID: "C-1")
        model.place = Place(section: .tasks, taskLayout: .board, cardID: nil)
        #expect(model.placePackage() == nil)

        model.place = Place(section: .tasks, taskLayout: .tree, cardID: "N-1")
        #expect(model.selection == .node("N-1"))
        #expect(model.placePackage() == nil)
    }

    private func makeModel(cardID: String) -> DeskModel {
        let snapshot = DeskSnapshot(
            cards: [
                WorkCard(id: "C-1", title: "Вернувшаяся карточка", column: .back, quadrant: 1, who: "Иван"),
                WorkCard(id: "C-2", title: "Новая карточка", column: .new, quadrant: 1, who: "Иван"),
            ],
            decisions: [
                Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос?", options: ["Да", "Нет"]),
                Decision(id: "D-2", group: .money, kind: "Деньги", title: "Нет денег", options: ["Ждать"], blocked: true),
            ],
            answers: [:],
            tree: [TreeNode(id: "N-1", kind: .project, name: "Проект")],
            rates: Rates(hours: "", client: "", internalRate: ""),
            settings: DeskSettings(
                showManage: true,
                showProject: true,
                showMoney: true,
                showClosed: false,
                place: Place(section: .tasks, taskLayout: .board, cardID: cardID),
                expanded: []
            ),
            people: []
        )
        return DeskModel(snapshot: snapshot, store: nil)
    }
}
