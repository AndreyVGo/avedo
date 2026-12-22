import Testing
@testable import DeskCore

@MainActor
struct ContractsTests {
    @Test func newContractBecomesACardInTheList() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        #expect(model.contracts.isEmpty)
        #expect(model.addContract(title: "   ") == nil)

        let id = try #require(model.addContract(title: "  Договор D-010  "))
        let card = try #require(model.contractCard(id))
        #expect(card.title == "Договор D-010")
        #expect(card.kind == .contract)
        #expect(card.children.isEmpty)
        #expect(model.contracts.map(\.id) == [id])
        #expect(store.snapshot.contracts.map(\.id) == [id])
    }

    @Test func contractChildrenAreDocumentsAndEpics() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        let contract = try #require(model.addContract(title: "Договор D-011"))

        #expect(model.addContractChild(parentID: contract, kind: .contract, title: "Внутри договора") == nil)
        let amendment = try #require(model.addContractChild(parentID: contract, kind: .amendment, title: "ДС-1"))
        let appendix = try #require(model.addContractChild(parentID: contract, kind: .appendix, title: "Приложение 1"))
        let work = try #require(model.addContractChild(parentID: contract, kind: .work, title: "Рабочее задание"))
        let epic = try #require(model.addContractChild(parentID: contract, kind: .epic, title: "Эпик"))
        #expect(model.addContractChild(parentID: amendment, kind: .appendix, title: "Вложенное") == nil)
        #expect(model.addContractChild(parentID: appendix, kind: .work, title: "Вложенное") == nil)
        #expect(model.addContractChild(parentID: work, kind: .work, title: "Вложенное") == nil)
        #expect(model.addContractChild(parentID: epic, kind: .work, title: "Вложенное") == nil)
        #expect(model.addContractChild(parentID: "нет-такого", kind: .epic, title: "X") == nil)
        #expect(model.addContractChild(parentID: contract, kind: .epic, title: "  ") == nil)

        let card = try #require(model.contractCard(contract))
        #expect(card.children.map(\.id) == [amendment, appendix, work, epic])
        #expect(card.children.filter { $0.kind.isDocument }.map(\.kind) == [.amendment, .appendix, .work])
        #expect(card.children.filter { $0.kind == .epic }.map(\.id) == [epic])
        #expect(card.children.allSatisfy { $0.children.isEmpty })
        #expect(model.contractNode(work)?.kind == .work)
    }

    @Test func contractLinksToCompany() throws {
        var snapshot = DeskSnapshot.empty
        snapshot.companies = [
            Company(id: "company-a", name: "Первая", kind: .customer),
            Company(id: "company-b", name: "Вторая", kind: .vendor),
        ]
        let store = TestDeskStore(snapshot)
        let model = DeskModel.opening(store: store)

        let id = try #require(model.addContract(title: "Договор D-030", companyID: "company-a"))
        #expect(model.contractCard(id)?.companyID == "company-a")
        #expect(store.snapshot.contracts.first?.companyID == "company-a")
        #expect(model.contracts(ofCompany: "company-a").map(\.id) == [id])

        let unknown = try #require(model.addContract(title: "С неизвестной", companyID: "нет-такой"))
        #expect(model.contractCard(unknown)?.companyID == nil)

        model.setContractCompany(id, "company-b")
        #expect(model.contractCard(id)?.companyID == "company-b")

        model.setContractCompany(id, "нет-такой")
        #expect(model.contractCard(id)?.companyID == nil)

        model.setContractCompany(id, "company-a")
        let epic = try #require(model.addContractChild(parentID: id, kind: .epic, title: "Эпик"))
        model.setContractCompany(epic, "company-b")
        #expect(model.contractNode(epic)?.companyID == nil)
    }

    @Test func renameAndDeleteContractNodes() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        let contract = try #require(model.addContract(title: "Договор D-012"))
        let work = try #require(model.addContractChild(parentID: contract, kind: .work, title: "Работа"))

        model.renameContractNode(work, to: "  Новая работа  ")
        #expect(model.contractNode(work)?.title == "Новая работа")
        model.renameContractNode(work, to: "   ")
        #expect(model.contractNode(work)?.title == "Новая работа")

        model.deleteContractNode(work)
        #expect(model.contractNode(work) == nil)
        #expect(model.contractCard(contract)?.children.isEmpty == true)

        model.deleteContractNode(contract)
        #expect(model.contracts.isEmpty)
        #expect(store.snapshot.contracts.isEmpty)
    }

    @Test func branchOptionsComeFromDirectories() {
        var snapshot = DeskSnapshot.empty
        snapshot.companies = [
            Company(id: "c1", name: "Клиент", kind: .customer),
            Company(id: "c2", name: "Вендор", kind: .vendor),
        ]
        snapshot.contracts = [
            ContractNode(id: "k1", kind: .contract, title: "Договор D-001", children: [
                ContractNode(id: "k2", kind: .amendment, title: "ДС № 1"),
            ]),
        ]
        snapshot.tree = [
            TreeNode(id: "p1", kind: .project, name: "Демо", children: [
                TreeNode(id: "e1", kind: .epic, name: "Пилот"),
            ]),
            TreeNode(id: "p2", kind: .project, name: "Ещё проект"),
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        #expect(model.branchOptions(for: .customer) == ["Клиент"])
        #expect(model.branchOptions(for: .contract) == ["Договор D-001"])
        #expect(model.branchOptions(for: .project) == ["Демо", "Ещё проект"])
        #expect(model.branchOptions(for: .custom).isEmpty)
    }

    @Test func undoRestoresContractsAndChildren() throws {
        let store = TestDeskStore(.empty)
        let model = DeskModel.opening(store: store)
        let contract = try #require(model.addContract(title: "Договор D-013"))
        _ = try #require(model.addContractChild(parentID: contract, kind: .epic, title: "Эпик"))
        model.undo()
        #expect(model.contractNode(contract)?.children.isEmpty == true)
        model.undo()
        #expect(model.contracts.isEmpty)
        #expect(!model.canUndo)
    }
}
