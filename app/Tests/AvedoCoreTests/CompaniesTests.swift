import Testing
@testable import AvedoCore

@MainActor
struct CompaniesTests {
    @Test func addUpdateAndDeleteCompany() throws {
        let store = TestAvedoStore(.empty)
        let model = AvedoModel.opening(store: store)
        #expect(model.companies.isEmpty)
        #expect(model.addCompany(name: "   ", kind: .customer) == nil)

        let id = try #require(model.addCompany(
            name: "  АО «Ромашка»  ",
            kind: .customer,
            email: "office@romashka.example",
            phone: "  ",
            note: "Основной заказчик"
        ))
        let company = try #require(model.company(id))
        #expect(company.name == "АО «Ромашка»")
        #expect(company.kind == .customer)
        #expect(company.email == "office@romashka.example")
        #expect(company.phone == nil)

        model.updateCompany(id, name: "АО «Ромашка-2»", kind: .vendor, email: nil, phone: "+7 900 1", note: nil)
        #expect(model.company(id)?.name == "АО «Ромашка-2»")
        #expect(model.company(id)?.kind == .vendor)
        #expect(model.company(id)?.email == nil)

        model.deleteCompany(id)
        #expect(model.company(id) == nil)
        #expect(store.snapshot.companies.isEmpty)
    }

    @Test func companyLinksPeopleAndContracts() throws {
        let store = TestAvedoStore(.empty)
        let model = AvedoModel.opening(store: store)
        let company = try #require(model.addCompany(name: "АО «Заказчик»", kind: .customer))
        let other = try #require(model.addCompany(name: "ООО «Вендор»", kind: .vendor))

        let person = try #require(model.addPerson(name: "Иван", kind: .employee, companyID: company))
        #expect(model.people.first { $0.id == person }?.companyID == company)
        #expect(model.people(ofCompany: company).map(\.id) == [person])

        model.updatePerson(person, name: "Иван", kind: .employee, email: nil, phone: nil, note: nil, companyID: other)
        #expect(model.people.first { $0.id == person }?.companyID == other)
        model.updatePerson(person, name: "Иван", kind: .employee, email: nil, phone: nil, note: nil, companyID: "нет-такой")
        #expect(model.people.first { $0.id == person }?.companyID == nil)

        let contract = try #require(model.addContract(title: "Договор D-040", companyID: company))
        #expect(model.contracts(ofCompany: company).map(\.id) == [contract])

        model.updatePerson(person, name: "Иван", kind: .employee, email: nil, phone: nil, note: nil, companyID: company)
        model.deleteCompany(company)
        #expect(model.company(company) == nil)
        #expect(model.people.first { $0.id == person }?.companyID == nil)
        #expect(model.contractCard(contract)?.companyID == nil)
    }

    @Test func companiesFilterByKind() {
        var snapshot = AvedoSnapshot.empty
        snapshot.companies = [
            Company(id: "c1", name: "Клиент", kind: .customer),
            Company(id: "c2", name: "Подрядчик", kind: .contractor),
            Company(id: "c3", name: "Вендор", kind: .vendor),
        ]
        let model = AvedoModel(snapshot: snapshot, store: nil)
        #expect(model.companies(of: nil).count == 3)
        #expect(model.companies(of: .customer).map(\.id) == ["c1"])
        #expect(model.companies(of: .contractor).map(\.id) == ["c2"])
        #expect(model.companies(of: .vendor).map(\.id) == ["c3"])
    }

    @Test func companiesSectionOpens() {
        let model = AvedoModel(snapshot: .empty, store: nil)
        model.show(section: .companies)
        #expect(model.place.section == .companies)
        #expect(model.mainScreenKind == nil)
    }
}
