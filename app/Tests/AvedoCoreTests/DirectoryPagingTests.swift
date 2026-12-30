import Testing
@testable import AvedoCore

@MainActor
struct DirectoryPagingTests {
    @Test func directoryPagesSliceFilterAndSearchWithoutLosingTotal() throws {
        var snapshot = AvedoSnapshot.empty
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
        let model = AvedoModel(snapshot: snapshot, store: nil)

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

    @Test func directorySearchCoversPeopleProjectsAndContactFields() {
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [
            Company(id: "c1", name: "Ромашка", kind: .customer, note: "Москва"),
            Company(id: "c2", name: "Лютик", kind: .vendor),
        ]
        snapshot.people = [
            Person(
                id: "p1",
                name: "Анна",
                kind: .customer,
                email: "anna@romashka.ru",
                phone: "+7 900 000-00-01",
                note: "Бухгалтерия",
                companyID: "c1"
            )
        ]
        snapshot.contracts = [
            ContractNode(
                id: "k1",
                kind: .contract,
                title: "Портал",
                participants: [ProjectParticipant(kind: .company, entityID: "c1", role: .customer)]
            )
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)

        #expect(model.companyPage(query: "анна", limit: 10).items.map(\.id) == ["c1"])
        #expect(model.companyPage(query: "москва", limit: 10).items.map(\.id) == ["c1"])
        #expect(model.companyPage(query: "портал", limit: 10).items.map(\.id) == ["c1"])
        #expect(model.personPage(query: "anna@romashka", limit: 10).items.map(\.id) == ["p1"])
        #expect(model.personPage(query: "бухгалтерия", limit: 10).items.map(\.id) == ["p1"])
        #expect(model.personPage(query: "+7 900", limit: 10).items.map(\.id) == ["p1"])
    }
}
