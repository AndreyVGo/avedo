import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct PeopleStoreTests {
    @Test func peopleRoundTripThroughPeopleJSON() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = AvedoSnapshot.sample()
        try FileAvedoStore(directory: folder).save(snapshot)

        let raw = try String(contentsOf: folder.appendingPathComponent("people.json"), encoding: .utf8)
        #expect(raw.contains("employee"))
        #expect(raw.contains("customer"))
        #expect(raw.contains("Иван Петров"))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.people == snapshot.people)
        #expect(loaded == snapshot)
    }

    @Test func missingPeopleFileReadsAsEmptyListAndIsCreatedOnSave() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, cardID: nil, section: "today", taskID: nil)
        let store = FileAvedoStore(directory: folder)
        let loaded = try store.load()
        #expect(loaded.people.isEmpty)

        let model = AvedoModel.opening(store: store)
        #expect(model.people.isEmpty)
        let id = try #require(model.addPerson(name: "Первый клиент", kind: .customer, email: "office@client.example"))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("people.json").path))

        let reloaded = try store.load()
        #expect(reloaded.people.map(\.id) == [id])
        #expect(reloaded.people.first?.kind == .customer)
        #expect(reloaded.people.first?.email == "office@client.example")
    }

    @Test func peopleEditsLandInPeopleFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        try store.save(.sample())
        let model = AvedoModel.opening(store: store)

        let id = try #require(model.addPerson(name: "Мария", kind: .employee, phone: "+7 900 000-33-44"))
        let gone = try #require(model.addPerson(name: "Временный", kind: .vendor))
        model.updatePerson(id, name: "Мария Петрова", kind: .contractor, email: "maria@example.ru", phone: nil, note: "Ведёт проект")
        model.deletePerson(gone)

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(!loaded.people.contains { $0.id == gone })
        let saved = try #require(loaded.people.first { $0.id == id })
        #expect(saved.name == "Мария Петрова")
        #expect(saved.kind == .contractor)
        #expect(saved.email == "maria@example.ru")
        #expect(saved.phone == nil)
        #expect(saved.note == "Ведёт проект")
    }

    @Test func boardTaskAndResponsibleLandInFiles() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileAvedoStore(directory: folder)
        try store.save(.sample())
        let model = AvedoModel.opening(store: store)

        let id = try #require(model.createTask(named: "Сверка акта за июль", column: .wait))
        model.setWho(id, "Сергей Иванов")
        model.setCustomer(id, "АО «Заказчик»")

        let task = try String(contentsOf: folder.appendingPathComponent("tasks/\(id).md"), encoding: .utf8)
        #expect(task.contains("column: wait"))
        #expect(task.contains("who: \"Сергей Иванов\""))
        #expect(task.contains("customer: АО «Заказчик»"))

        let loaded = try FileAvedoStore(directory: folder).load()
        let card = try #require(loaded.cards.first { $0.id == id })
        #expect(card.column == .wait)
        #expect(card.who == "Сергей Иванов")
        #expect(card.branches.contains { $0.kind == .customer && $0.name == "АО «Заказчик»" })
    }

    @Test func badPeopleFileIsReportedAsUnreadableStore() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, cardID: nil, section: "today", taskID: nil)
        let people = #"[{"id":"p-1","name":"X","kind":"alien"}]"#
        try Data(people.utf8).write(to: folder.appendingPathComponent("people.json"))
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.people.isEmpty)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }
}
