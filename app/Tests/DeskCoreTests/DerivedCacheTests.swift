import Foundation
import Testing
@testable import DeskCore

@MainActor
struct DerivedCacheTests {
    private func fixture() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(
                id: "T-1",
                title: "Вернувшаяся",
                column: .back,
                quadrant: 1,
                who: "Иван",
                branches: [TaskBranch(kind: .customer, name: "Клиент")]
            ),
            WorkCard(
                id: "T-2",
                title: "Новая",
                column: .new,
                quadrant: 1,
                who: "Пётр",
                branches: [TaskBranch(kind: .customer, name: " клиент ")]
            ),
            WorkCard(
                id: "T-3",
                title: "Работа",
                column: .work,
                quadrant: 2,
                branches: [TaskBranch(kind: .customer, name: "Другой")]
            ),
            WorkCard(id: "T-4", title: "Ждём", column: .wait, quadrant: 3),
        ]
        snapshot.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос?", options: ["Да"]),
            Decision(id: "D-2", group: .money, kind: "Ставка", title: "Деньги?", options: ["Да"], blocked: true),
        ]
        snapshot.tree = [
            TreeNode(id: "p", kind: .project, name: "Проект", children: [
                TreeNode(id: "e", kind: .epic, name: "Эпик", children: [
                    TreeNode(id: "t", kind: .task, name: "Нужная задача"),
                    TreeNode(id: "u", kind: .task, name: "Другая"),
                ]),
            ]),
        ]
        snapshot.people = [
            Person(id: "c1", name: "Клиент", kind: .customer, companyID: "co1"),
            Person(id: "e1", name: "Иван", kind: .employee, companyID: "co1"),
            Person(id: "v1", name: "Вендор", kind: .vendor, companyID: "co2"),
            Person(id: "e2", name: "Пётр", kind: .contractor),
        ]
        snapshot.companies = [
            Company(id: "co1", name: "Клиент", kind: .customer),
            Company(id: "co2", name: "Вендор", kind: .vendor),
        ]
        snapshot.contracts = [
            ContractNode(id: "k1", kind: .contract, title: "Договор", companyID: "co1", children: [
                ContractNode(id: "k2", kind: .amendment, title: "ДС"),
                ContractNode(id: "k3", kind: .epic, title: "Эпик"),
                ContractNode(id: "k4", kind: .appendix, title: "Приложение"),
            ]),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "T-1")
        snapshot.settings.expanded = ["p"]
        return snapshot
    }

    private func normalized(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func match(_ text: String, _ query: String) -> Bool {
        let needle = normalized(query)
        return needle.isEmpty || text.lowercased().contains(needle)
    }

    private func expectedBoard(_ model: DeskModel, _ column: WorkColumn) -> [String] {
        model.cards
            .filter { $0.column == column && match($0.id + " " + $0.title, model.query) }
            .map(\.id)
    }

    private func expectedMatrix(_ model: DeskModel, _ quadrant: Int) -> [String] {
        model.cards
            .filter { $0.quadrant == quadrant && match($0.id + " " + $0.title, model.query) }
            .map(\.id)
    }

    private func expectedToday(_ model: DeskModel) -> [String] {
        model.cards
            .filter { ($0.column == .back || $0.quadrant == 1) && match($0.id + " " + $0.title, model.query) }
            .map(\.id)
    }

    private func expectedDecisions(_ model: DeskModel, _ group: DecisionGroup) -> [String] {
        model.decisions
            .filter { $0.group == group && match($0.id + " " + $0.title, model.query) }
            .map(\.id)
    }

    @Test func filteredCardsAreBuiltOnceAndInvalidatedByQueryCardsAndUndo() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.cardsDerivedBuilds == 0)
        #expect(model.decisionsDerivedBuilds == 0)

        for column in WorkColumn.allCases {
            #expect(model.boardCards(in: column).map(\.id) == expectedBoard(model, column))
        }
        for quadrant in 1 ... 4 {
            #expect(model.matrixCards(in: quadrant).map(\.id) == expectedMatrix(model, quadrant))
        }
        #expect(model.todayCards().map(\.id) == expectedToday(model))
        #expect(model.todayDecisions(in: .manage).map(\.id) == expectedDecisions(model, .manage))
        #expect(model.todayDecisions(in: .money).map(\.id) == expectedDecisions(model, .money))
        #expect(model.filteredCards.map(\.id) == ["T-1", "T-2", "T-3", "T-4"])
        #expect(model.cardsDerivedBuilds == 1)
        #expect(model.decisionsDerivedBuilds == 1)

        _ = model.boardCards(in: .new)
        _ = model.matrixCards(in: 2)
        _ = model.todayCards()
        _ = model.todayDecisions(in: .manage)
        #expect(model.cardsDerivedBuilds == 1)
        #expect(model.decisionsDerivedBuilds == 1)

        model.query = "Вернувшаяся"
        #expect(model.filteredCards.map(\.id) == ["T-1"])
        #expect(model.boardCards(in: .back).map(\.id) == ["T-1"])
        #expect(model.todayCards().map(\.id) == ["T-1"])
        #expect(model.cardsDerivedBuilds == 2)
        #expect(model.todayDecisions(in: .manage).isEmpty)
        #expect(model.decisionsDerivedBuilds == 2)

        #expect(model.updateCard("T-1") { $0.title = "Изменено" })
        #expect(model.boardCards(in: .back).isEmpty)
        #expect(model.cardsDerivedBuilds == 3)

        model.undo()
        #expect(model.card("T-1")?.title == "Вернувшаяся")
        #expect(model.boardCards(in: .back).map(\.id) == ["T-1"])
        #expect(model.cardsDerivedBuilds == 4)

        model.query = ""
        model.cards = [
            WorkCard(id: "T-9", title: "Новая", column: .back, quadrant: 1),
        ]
        #expect(model.filteredCards.map(\.id) == ["T-9"])
        #expect(model.boardCards(in: .back).map(\.id) == ["T-9"])
        #expect(model.cardsDerivedBuilds == 5)
        #expect(model.todayDecisions(in: .manage).map(\.id) == ["D-1"])

        model.decisions = [
            Decision(id: "D-9", group: .manage, kind: "Ответить", title: "Ещё?", options: ["Да"]),
        ]
        #expect(model.todayDecisions(in: .manage).map(\.id) == ["D-9"])
        #expect(model.decisionsDerivedBuilds == 4)
    }

    @Test func waitingCacheInvalidatesOnQueryAnswerCardAndDecisionChanges() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.waiting.map(\.id) == ["T-1", "D-1", "D-2"])
        #expect(model.waitingBuilds == 1)
        _ = model.waiting
        #expect(model.waitingBuilds == 1)

        model.query = "T-2"
        #expect(model.waiting.map(\.id) == ["D-1", "D-2"])
        #expect(model.waitingBuilds == 2)

        model.query = ""
        #expect(model.waiting.map(\.id) == ["T-1", "D-1", "D-2"])
        #expect(model.waitingBuilds == 3)

        model.answer("D-1", "Да")
        #expect(model.waiting.map(\.id) == ["T-1", "D-2"])
        #expect(model.waitingBuilds == 4)

        model.move("T-1", to: .work)
        #expect(model.waiting.map(\.id) == ["D-2"])
        #expect(model.waitingBuilds == 5)

        model.undo()
        #expect(model.card("T-1")?.column == .back)
        #expect(model.waiting.map(\.id) == ["T-1", "D-2"])
        #expect(model.waitingBuilds == 6)

        model.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Ответить", title: "Вопрос?", options: ["Да"]),
            Decision(id: "D-2", group: .money, kind: "Ставка", title: "Деньги?", options: ["Да"], blocked: true),
            Decision(id: "D-9", group: .manage, kind: "Ответить", title: "Ещё?", options: ["Да"]),
        ]
        #expect(model.waiting.map(\.id) == ["T-1", "D-2", "D-9"])
        #expect(model.waitingBuilds == 7)
    }

    @Test func idIndexesAreCachedAndInvalidatedByChangesAndUndo() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.card("T-2")?.title == "Новая")
        #expect(model.cardIndexBuilds == 1)
        #expect(model.card("T-3")?.title == "Работа")
        #expect(model.cardIndexBuilds == 1)
        #expect(model.card("missing") == nil)
        #expect(model.cardIndexBuilds == 1)
        #expect(model.decision("D-1")?.title == "Вопрос?")
        #expect(model.decisionIndexBuilds == 1)
        #expect(model.decision("D-2")?.blocked == true)
        #expect(model.decisionIndexBuilds == 1)
        #expect(model.node("t")?.name == "Нужная задача")
        #expect(model.treeIndexBuilds == 1)
        #expect(model.node("missing") == nil)
        #expect(model.treeIndexBuilds == 1)
        #expect(model.structuralParent(of: "t") == "e")
        #expect(model.structuralParent(of: "u") == "e")
        #expect(model.structuralParent(of: "p") == nil)
        #expect(model.structuralParent(of: "missing") == nil)
        #expect(model.treeIndexBuilds == 1)

        #expect(model.updateCard("T-2") { $0.title = "Новое имя" })
        #expect(model.card("T-2")?.title == "Новое имя")
        #expect(model.cardIndexBuilds == 2)
        model.undo()
        #expect(model.card("T-2")?.title == "Новая")
        #expect(model.cardIndexBuilds == 3)

        model.decisions = model.decisions + [
            Decision(id: "D-9", group: .manage, kind: "Ответить", title: "Ещё?", options: ["Да"]),
        ]
        #expect(model.decision("D-9")?.title == "Ещё?")
        #expect(model.decisionIndexBuilds == 2)

        model.renameNode("t", to: "Новое имя узла")
        #expect(model.node("t")?.name == "Новое имя узла")
        #expect(model.structuralParent(of: "t") == "e")
        #expect(model.treeIndexBuilds == 2)
        model.undo()
        #expect(model.node("t")?.name == "Нужная задача")
        #expect(model.treeIndexBuilds == 3)

        model.tree = [TreeNode(id: "new-root", kind: .project, name: "Новый")]
        #expect(model.node("t") == nil)
        #expect(model.node("new-root")?.name == "Новый")
        #expect(model.structuralParent(of: "new-root") == nil)
        #expect(model.treeIndexBuilds == 4)
    }

    @Test func treeRowsAreCachedAndInvalidatedByExpandedQueryAndTree() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.treeRows().map(\.id) == ["p", "e"])
        #expect(model.treeRowsBuilds == 1)
        let first = model.treeRows()
        #expect(first.map(\.depth) == [0, 1])
        #expect(first.map(\.isOpen) == [true, false])
        #expect(first.map(\.hasChildren) == [true, true])
        #expect(model.treeRowsBuilds == 1)

        model.expanded = ["p", "e"]
        #expect(model.treeRows().map(\.id) == ["p", "e", "t", "u"])
        #expect(model.treeRowsBuilds == 2)
        _ = model.treeRows()
        #expect(model.treeRowsBuilds == 2)

        model.expanded.remove("e")
        #expect(model.treeRows().map(\.id) == ["p", "e"])
        #expect(model.treeRowsBuilds == 3)

        model.query = "Нужная"
        #expect(model.treeRows().map(\.id) == ["p", "e", "t"])
        #expect(model.treeRows().last?.isOpen == false)
        #expect(model.treeRowsBuilds == 4)
        _ = model.treeRows()
        #expect(model.treeRowsBuilds == 4)

        model.renameNode("t", to: "Совсем другое")
        #expect(model.treeRows().isEmpty)
        #expect(model.treeRowsBuilds == 5)
        model.undo()
        #expect(model.treeRows().map(\.id) == ["p", "e", "t"])
        #expect(model.treeRowsBuilds == 6)

        model.query = ""
        #expect(model.treeRows().map(\.id) == ["p", "e"])
        #expect(model.treeRowsBuilds == 7)

        model.tree = [
            TreeNode(id: "solo", kind: .task, name: "Один"),
        ]
        #expect(model.treeRows().map(\.id) == ["solo"])
        #expect(model.treeRowsBuilds == 8)
    }

    @Test func branchOptionsAndTreeDestinationsAreCachedAndInvalidated() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.branchOptions(for: .customer) == ["Клиент"])
        #expect(model.branchOptions(for: .contract) == ["Договор"])
        #expect(model.branchOptions(for: .project) == ["Проект"])
        #expect(model.branchOptions(for: .custom).isEmpty)
        #expect(model.branchOptionsBuilds == 1)
        _ = model.branchOptions(for: .customer)
        _ = model.branchOptions(for: .custom)
        #expect(model.branchOptionsBuilds == 1)

        _ = model.addCompany(name: "Ещё клиент", kind: .customer)
        #expect(model.branchOptions(for: .customer) == ["Клиент", "Ещё клиент"])
        #expect(model.branchOptionsBuilds == 2)

        _ = model.addContract(title: "Договор 2")
        #expect(model.branchOptions(for: .contract) == ["Договор", "Договор 2"])
        #expect(model.branchOptionsBuilds == 3)

        model.tree.append(TreeNode(id: "p2", kind: .project, name: "Проект 2"))
        #expect(model.branchOptions(for: .project) == ["Проект", "Проект 2"])
        #expect(model.branchOptionsBuilds == 4)

        let destinations = model.parentChoices()
        #expect(destinations.map(\.id) == ["p", "e", "t", "u", "p2"])
        #expect(destinations.first?.title == "проект · Проект")
        #expect(model.treeDestinationsBuilds == 1)
        _ = model.parentChoices()
        #expect(model.treeDestinationsBuilds == 1)

        let before = model.moveDestinations(for: "e")
        #expect(before.map(\.id) == ["p", "p2"])
        #expect(model.moveDestinationsBuilds == 1)
        _ = model.moveDestinations(for: "e")
        #expect(model.moveDestinationsBuilds == 1)
        #expect(model.moveDestinations(for: "missing").isEmpty)
        #expect(model.moveDestinationsBuilds == 2)
        _ = model.moveDestinations(for: "missing")
        #expect(model.moveDestinationsBuilds == 2)

        model.renameNode("e", to: "Новый эпик")
        #expect(model.parentChoices().first { $0.id == "e" }?.title == "эпик · Новый эпик")
        #expect(model.treeDestinationsBuilds == 2)
        #expect(model.moveDestinations(for: "e").map(\.id) == ["p", "p2"])
        #expect(model.moveDestinationsBuilds == 3)

        #expect(model.moveNode("u", toParent: nil))
        #expect(model.structuralParent(of: "u") == nil)
        #expect(model.moveDestinations(for: "e").map(\.id) == ["p", "p2", "u"])
        #expect(model.moveDestinationsBuilds == 4)
    }

    @Test func directoryCachesInvalidateOnDirectoriesAndCards() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.companyNamesMap() == ["co1": "Клиент", "co2": "Вендор"])
        #expect(model.companyNamesBuilds == 1)
        _ = model.companyNamesMap()
        #expect(model.companyNamesBuilds == 1)

        _ = model.addCompany(name: "Третья", kind: .vendor)
        #expect(model.companyNamesMap().count == 3)
        #expect(model.companyNamesBuilds == 2)
        model.updateCompany("co2", name: "Вендор 2", kind: .vendor, email: nil, phone: nil, note: nil)
        #expect(model.companyNamesMap()["co2"] == "Вендор 2")
        #expect(model.companyNamesBuilds == 3)
        model.deleteCompany("co1")
        #expect(model.companyNamesMap()["co1"] == nil)
        #expect(model.companyNamesBuilds == 4)

        let fresh = DeskModel(snapshot: fixture(), store: nil)
        let counts = fresh.personCardCounts()
        #expect(counts == ["c1": 2, "e1": 1, "v1": 0, "e2": 1])
        #expect(fresh.personCountsBuilds == 1)
        _ = fresh.personCardCounts()
        #expect(fresh.personCountsBuilds == 1)
        #expect(fresh.cardCount(for: fresh.people[0]) == 2)
        #expect(fresh.cardCount(for: fresh.people[1]) == 1)
        #expect(fresh.cardCount(for: fresh.people[2]) == 0)
        #expect(fresh.cards(ofCustomer: "Клиент").map(\.id) == ["T-1", "T-2"])
        #expect(fresh.cardsLookupBuilds == 1)
        _ = fresh.cards(ofCustomer: " клиент ")
        #expect(fresh.cardsLookupBuilds == 1)

        #expect(fresh.updateCard("T-2") { $0.who = "Иван" })
        #expect(fresh.personCardCounts() == ["c1": 2, "e1": 2, "v1": 0, "e2": 0])
        #expect(fresh.personCountsBuilds == 2)
        #expect(fresh.cardsLookupBuilds == 2)
        fresh.undo()
        #expect(fresh.personCardCounts() == ["c1": 2, "e1": 1, "v1": 0, "e2": 1])
        #expect(fresh.personCountsBuilds == 3)

        _ = fresh.addPerson(name: "Новый", kind: .customer)
        #expect(fresh.personCardCounts().count == 5)
        #expect(fresh.personCountsBuilds == 4)

        let companies = fresh.companyCounts()
        #expect(companies.people == ["co1": 2, "co2": 1])
        #expect(companies.contracts == ["co1": 1])
        #expect(fresh.companyCountsBuilds == 1)
        _ = fresh.companyCounts()
        #expect(fresh.companyCountsBuilds == 1)
        #expect(fresh.people(ofCompany: "co1").map(\.id) == ["c1", "e1"])
        #expect(fresh.contracts(ofCompany: "co1").map(\.id) == ["k1"])
        fresh.updatePerson("e1", name: "Иван", kind: .employee, email: nil, phone: nil, note: nil, companyID: "co2")
        #expect(fresh.companyCounts().people == ["co1": 1, "co2": 2])
        #expect(fresh.companyCountsBuilds == 2)
        #expect(fresh.people(ofCompany: "co2").map(\.id) == ["e1", "v1"])
        fresh.setContractCompany("k1", "co2")
        #expect(fresh.companyCounts().contracts == ["co2": 1])
        #expect(fresh.companyCountsBuilds == 3)
        #expect(fresh.contracts(ofCompany: "co2").map(\.id) == ["k1"])

        #expect(fresh.contractNode("k3")?.title == "Эпик")
        #expect(fresh.contractIndexBuilds == 2)
        #expect(fresh.contractNode("missing") == nil)
        #expect(fresh.contractIndexBuilds == 2)
        let childCounts = fresh.contractChildCounts("k1")
        #expect(childCounts.documents == 2)
        #expect(childCounts.epics == 1)
        #expect(childCounts.amendments == 1)
        #expect(fresh.contractIndexBuilds == 2)
        _ = fresh.addContractChild(parentID: "k1", kind: .epic, title: "Второй эпик")
        #expect(fresh.contractChildCounts("k1").epics == 2)
        #expect(fresh.contractIndexBuilds == 3)
        fresh.undo()
        #expect(fresh.contractChildCounts("k1").epics == 1)
        #expect(fresh.contractIndexBuilds == 4)
    }

    @Test func moneyDayPlanAndTaskWindowCachesInvalidate() {
        let model = DeskModel(snapshot: fixture(), store: nil)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
        #expect(model.moneyDerivedBuilds == 1)
        _ = model.hoursLine
        _ = model.costLine
        _ = model.marginLine
        #expect(model.moneyDerivedBuilds == 1)

        model.hoursDraft = "10"
        model.clientDraft = "3 500"
        model.internalDraft = "2 000"
        model.applyMoney()
        #expect(model.hoursLine.value == "10 ч")
        #expect(model.costLine.value.filter(\.isNumber) == "35000")
        #expect(model.marginLine.value.filter(\.isNumber) == "15000")
        #expect(model.moneyDerivedBuilds == 2)
        _ = model.costLine
        #expect(model.moneyDerivedBuilds == 2)
        model.undo()
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.moneyDerivedBuilds == 3)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = model.dayPlan(now: now)
        #expect(plan.tasks.map(\.id) == ["T-1", "T-2"])
        #expect(model.dayPlanBuilds == 1)
        _ = model.dayPlan(now: now.addingTimeInterval(3600))
        #expect(model.dayPlanBuilds == 1)

        model.move("T-1", to: .done)
        let afterMove = model.dayPlan(now: now)
        #expect(afterMove.tasks.map(\.id) == ["T-2"])
        #expect(model.dayPlanBuilds == 2)
        model.undo()
        #expect(model.dayPlan(now: now).tasks.map(\.id) == ["T-1", "T-2"])
        #expect(model.dayPlanBuilds == 3)

        model.planEvents = [
            DeskEvent(
                id: "ev-1",
                calendarID: "home",
                calendarTitle: "Дом",
                title: "Планёрка",
                starts: now,
                ends: now.addingTimeInterval(3600),
                allDay: false
            ),
        ]
        let withEvent = model.dayPlan(now: now)
        #expect(withEvent.meetings.map(\.title) == ["Планёрка"])
        #expect(model.dayPlanBuilds == 4)
        _ = model.dayPlan(now: now)
        #expect(model.dayPlanBuilds == 4)

        #expect(model.customerOptions == ["Клиент"])
        #expect(model.customerOptionsBuilds == 1)
        _ = model.customerOptions
        #expect(model.customerOptionsBuilds == 1)
        _ = model.addPerson(name: "Клиент 2", kind: .customer)
        #expect(model.customerOptions == ["Клиент", "Клиент 2"])
        #expect(model.customerOptionsBuilds == 2)
        _ = model.addCompany(name: "Клиент 3", kind: .customer)
        #expect(model.customerOptions.contains("Клиент 3"))
        #expect(model.customerOptionsBuilds == 3)

        #expect(model.responsiblePersonNames == ["Клиент", "Иван", "Вендор", "Пётр", "Клиент 2"])
        _ = model.addPerson(name: "Анна", kind: .employee)
        _ = model.addPerson(name: "Друг", kind: .other)
        #expect(model.responsiblePersonNames == ["Клиент", "Иван", "Вендор", "Пётр", "Клиент 2", "Анна", "Друг"])
    }
}
