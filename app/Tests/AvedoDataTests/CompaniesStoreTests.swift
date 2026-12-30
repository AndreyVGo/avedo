import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct CompaniesStoreTests {
    @Test func companiesRoundTripThroughCompaniesJSON() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = AvedoSnapshot.sample()
        try FileAvedoStore(directory: folder).save(snapshot)

        let raw = try String(contentsOf: folder.appendingPathComponent("companies.json"), encoding: .utf8)
        #expect(raw.contains("АО «Заказчик»"))
        #expect(raw.contains("customer"))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.companies == snapshot.companies)
        #expect(loaded == snapshot)
    }

    @Test func missingCompaniesFileReadsAsEmptyAndIsCreatedOnSave() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        try store.save(.empty)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("companies.json"))
        #expect(try store.load().companies.isEmpty)

        let model = AvedoModel.opening(store: store)
        let id = try #require(model.addCompany(name: "Новая компания", kind: .customer))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("companies.json").path))

        let reloaded = try FileAvedoStore(directory: folder).load()
        #expect(reloaded.companies.map(\.id) == [id])
        #expect(reloaded.companies.first?.name == "Новая компания")
    }

    @Test func companyLinksSurviveReread() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        try store.save(.empty)
        let model = AvedoModel.opening(store: store)

        let company = try #require(model.addCompany(name: "АО «Ромашка»", kind: .customer))
        let person = try #require(model.addPerson(name: "Иван", kind: .employee, companyID: company))
        let contract = try #require(model.addContract(title: "Договор D-050", companyID: company))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.people.first { $0.id == person }?.companyID == company)
        #expect(loaded.contracts.first { $0.id == contract }?.companyID == company)
    }

    @Test func contractWithUnknownCompanyIsRejectedOnRead() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.empty)
        let bad = #"[{"id":"c-1","kind":"contract","title":"Договор","companyID":"нет-такой","children":[]}]"#
        try Data(bad.utf8).write(to: folder.appendingPathComponent("contracts.json"))
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.contracts.isEmpty)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }
}
