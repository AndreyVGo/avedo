import Testing
@testable import DeskCore

@MainActor
struct DirectoryPagingTests {
    @Test func directoryPagesSliceFilterAndSearchWithoutLosingTotal() throws {
        var snapshot = DeskSnapshot.empty
        snapshot.companies = (0..<36).map { index in
            Company(
                id: "c\(index)",
                name: index == 34 ? "Альфа" : String(format: "Компания %02d", index),
                kind: index.isMultiple(of: 2) ? .customer : .vendor
            )
        }
        snapshot.people = (0..<32).map { index in
            Person(
                id: "p\(index)",
                name: index == 31 ? "Альфа Контакт" : "Контакт \(index)",
                kind: .employee,
                companyID: index.isMultiple(of: 2) ? "c0" : nil
            )
        }
        snapshot.contracts = [
            ContractNode(
                id: "k1",
                kind: .contract,
                title: "Проект с Альфа",
                participants: [ProjectParticipant(kind: .company, entityID: "c34", role: .customer)]
            ),
            ContractNode(id: "k2", kind: .contract, title: "Другой проект")
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)

        let first = model.companyPage(offset: 0, limit: 30)
        #expect(first.items.count == 30)
        #expect(first.total == 36)
        #expect(first.hasMore)
        let rest = model.companyPage(offset: 30, limit: 30)
        #expect(rest.items.count == 6)
        #expect(rest.hasMore == false)
        #expect(model.companyPage(offset: 99, limit: 30).items.isEmpty)

        let customers = model.companyPage(query: "заказчик", kind: .customer, offset: 0, limit: 100)
        #expect(customers.total == 18)
        #expect(customers.items.allSatisfy { $0.kind == .customer })
        let found = model.companyPage(query: "альфа", offset: 0, limit: 30, alphabetical: true)
        #expect(found.items.map(\.id) == ["c34"])
        #expect(model.hasCompany(named: "  альфа "))

        let noCompany = model.personPage(query: "без компании", offset: 0, limit: 10)
        #expect(noCompany.total == 16)
        #expect(noCompany.items.allSatisfy { $0.companyID == nil })
        let pagedPeople = model.personPage(offset: 0, limit: 30)
        #expect(pagedPeople.items.count == 30)
        #expect(pagedPeople.hasMore)

        let projects = model.contractPage(query: "альфа", offset: 0, limit: 50)
        #expect(projects.items.map(\.id) == ["k1"])
        #expect(model.contractPage(offset: 1, limit: 1).items.map(\.id) == ["k2"])
    }
}
