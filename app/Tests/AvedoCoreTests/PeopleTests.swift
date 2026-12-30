import Testing
@testable import AvedoCore

@MainActor
struct PeopleTests {
    @Test func peopleSectionOpens() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.show(section: .people)
        #expect(model.place.section == .people)
        #expect(model.mainScreenKind == nil)
    }

    @Test func peopleFilterByKind() {
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [
            Person(id: "a", name: "Анна", kind: .employee),
            Person(id: "b", name: "Борис", kind: .employee),
            Person(id: "c", name: "Вера", kind: .contractor),
            Person(id: "d", name: "Вендор", kind: .vendor),
            Person(id: "e", name: "Клиент", kind: .customer),
            Person(id: "f", name: "Друг", kind: .personal),
            Person(id: "g", name: "Прочий", kind: .other),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        #expect(Set(model.people(of: nil).map(\.id)) == ["a", "b", "c", "d", "e", "f", "g"])
        #expect(Set(model.people(of: .employee).map(\.id)) == ["a", "b"])
        #expect(Set(model.people(of: .contractor).map(\.id)) == ["c"])
        #expect(Set(model.people(of: .vendor).map(\.id)) == ["d"])
        #expect(Set(model.people(of: .customer).map(\.id)) == ["e"])
        #expect(Set(model.people(of: .personal).map(\.id)) == ["f"])
        #expect(Set(model.people(of: .other).map(\.id)) == ["g"])
        #expect(Set(model.responsiblePeople.map(\.id)) == ["a", "b", "c", "d", "e", "f", "g"])
        #expect(Set(model.customerPeople.map(\.id)) == ["e"])
    }

    @Test func addUpdateAndDeletePerson() throws {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let count = model.people.count
        #expect(model.addPerson(name: "   ", kind: .employee) == nil)

        let id = try #require(model.addPerson(
            name: "  Иван Петров  ",
            kind: .contractor,
            email: "  ivan@example.ru ",
            phone: "   ",
            note: ""
        ))
        #expect(model.people.count == count + 1)
        let added = try #require(model.people.first { $0.id == id })
        #expect(added.name == "Иван Петров")
        #expect(added.kind == .contractor)
        #expect(added.email == "ivan@example.ru")
        #expect(added.phone == nil)
        #expect(added.note == nil)

        model.updatePerson(id, name: "Иван Сидоров", kind: .employee, email: nil, phone: "+7 900 1", note: "Новый")
        let updated = try #require(model.people.first { $0.id == id })
        #expect(updated.name == "Иван Сидоров")
        #expect(updated.kind == .employee)
        #expect(updated.email == nil)
        #expect(updated.phone == "+7 900 1")
        #expect(updated.note == "Новый")

        model.deletePerson(id)
        #expect(model.people.contains { $0.id == id } == false)
        #expect(model.people.count == count)
    }

    @Test func personChangesPersistThroughStore() throws {
        let snapshot = AvedoSnapshot.empty
        let store = TestAvedoStore(snapshot)
        let model = AvedoModel(snapshot: snapshot, store: store)
        let before = store.saves

        let id = try #require(model.addPerson(name: "Новый человек", kind: .vendor))
        #expect(store.saves == before + 1)
        #expect(store.snapshot.people.contains { $0.id == id })

        model.updatePerson(id, name: "Вендор", kind: .vendor, email: "help@vendor.example", phone: nil, note: nil)
        #expect(store.snapshot.people.first { $0.id == id }?.email == "help@vendor.example")

        model.deletePerson(id)
        #expect(store.snapshot.people.contains { $0.id == id } == false)
        #expect(store.snapshot.people.count == snapshot.people.count)
    }

    @Test func createTaskInColumnLandsThereAndKeepsTree() throws {
        var snapshot = AvedoSnapshot.empty
        snapshot.tree = [
            TreeNode(id: "p", kind: .project, name: "Проект", children: [
                TreeNode(id: "t", kind: .task, name: "Задача"),
            ]),
        ]
        snapshot.settings.expanded = ["p"]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        let treeBefore = model.tree

        #expect(model.createTask(named: "   ", column: .wait) == nil)
        let id = try #require(model.createTask(named: "  Сверка акта за июль  ", column: .wait))
        let card = try #require(model.card(id))
        #expect(card.title == "Сверка акта за июль")
        #expect(card.column == .wait)
        #expect(model.boardCards(in: .wait).contains { $0.id == id })
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .board)
        #expect(model.card(id)?.parentID == nil)
        #expect(model.tree == treeBefore)
    }

    @Test func customerPageListsOnlyThatCustomersTasks() {
        var snapshot = AvedoSnapshot.empty
        snapshot.people = [
            Person(id: "c1", name: "Клиент Один", kind: .customer),
            Person(id: "c2", name: "Клиент Два", kind: .customer),
            Person(id: "e1", name: "Сотрудник", kind: .employee),
        ]
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1, who: "Сотрудник",
                     branches: [TaskBranch(kind: .customer, name: "Клиент Один")]),
            WorkCard(id: "T-2", title: "Вторая", column: .work, quadrant: 2, who: "Сотрудник",
                     branches: [TaskBranch(kind: .customer, name: " клиент один ")]),
            WorkCard(id: "T-3", title: "Чужая", column: .new, quadrant: 1,
                     branches: [TaskBranch(kind: .customer, name: "Клиент Два"), TaskBranch(kind: .project, name: "Клиент Один")]),
            WorkCard(id: "T-4", title: "Без заказчика", column: .new, quadrant: 1, who: "Сотрудник"),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        #expect(Set(model.cards(ofCustomer: "Клиент Один").map(\.id)) == ["T-1", "T-2"])
        #expect(model.cards(ofCustomer: "Клиент Два").map(\.id) == ["T-3"])
        #expect(model.cards(ofCustomer: "  ").isEmpty)

        #expect(model.cardCount(for: snapshot.people[0]) == 2)
        #expect(model.cardCount(for: snapshot.people[1]) == 1)
        #expect(model.cardCount(for: snapshot.people[2]) == 3)
    }

    @Test func createTaskInQuadrantLandsThere() throws {
        let model = AvedoModel(snapshot: .empty, store: nil)
        #expect(model.createTask(named: "   ", quadrant: 2) == nil)
        #expect(model.createTask(named: "Задача", quadrant: 0) == nil)
        #expect(model.createTask(named: "Задача", quadrant: 5) == nil)

        let id = try #require(model.createTask(named: "  Квадрантная задача  ", quadrant: 2))
        let card = try #require(model.card(id))
        #expect(card.title == "Квадрантная задача")
        #expect(card.quadrant == 2)
        #expect(card.column == .new)
        #expect(model.matrixCards(in: 2).contains { $0.id == id })
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .matrix)
        #expect(model.place.cardID == id)
    }

    @Test func createTaskInDoneColumnClosesTheCard() throws {
        let model = AvedoModel(snapshot: .empty, store: nil)
        let id = try #require(model.createTask(named: "Готово", column: .done))
        let card = try #require(model.card(id))
        #expect(card.column == .done)
        #expect(card.closed != nil)
        #expect(model.showClosed)
    }

    @Test func responsibleAndCustomerAreChosenForCard() throws {
        let model = AvedoModel(snapshot: cardSnapshot(), store: nil)
        model.setWho("T-158", "Мария Петрова")
        #expect(model.card("T-158")?.who == "Мария Петрова")
        model.setWho("T-158", "   ")
        #expect(model.card("T-158")?.who == nil)

        model.addBranch("T-158", kind: .contract, name: "D_001")
        model.setCustomer("T-158", "АО «Заказчик»")
        var customerNames = model.card("T-158")?.branches.filter { $0.kind == .customer }.map(\.name) ?? []
        #expect(customerNames == ["АО «Заказчик»"])

        model.setCustomer("T-158", "НПС")
        let branches = try #require(model.card("T-158")?.branches)
        customerNames = branches.filter { $0.kind == .customer }.map(\.name)
        #expect(customerNames == ["НПС"])
        #expect(branches.contains { $0.kind == .contract && $0.name == "D_001" })

        model.setCustomer("T-158", nil)
        let cleared = try #require(model.card("T-158")?.branches)
        #expect(!cleared.contains { $0.kind == .customer })
        #expect(cleared.contains { $0.kind == .contract && $0.name == "D_001" })
    }

    @Test func cardWhoAndCustomerPersistThroughStore() {
        let snapshot = cardSnapshot()
        let store = TestAvedoStore(snapshot)
        let model = AvedoModel(snapshot: snapshot, store: store)

        model.setWho("T-158", "Сергей Иванов")
        #expect(store.snapshot.cards.first { $0.id == "T-158" }?.who == "Сергей Иванов")
        model.setCustomer("T-158", "АО «Заказчик»")
        #expect(store.snapshot.cards.first { $0.id == "T-158" }?
            .branches.contains { $0.kind == .customer && $0.name == "АО «Заказчик»" } == true)
    }

    private func cardSnapshot() -> AvedoSnapshot {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-158", title: "Карточка", column: .new, quadrant: 1),
        ]
        return snapshot
    }
}
