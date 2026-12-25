import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct ContractsStoreTests {
    @Test func contractsRoundTripThroughContractsJSON() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let snapshot = DeskSnapshot.sample()
        try FileDeskStore(directory: folder).save(snapshot)

        let raw = try String(contentsOf: folder.appendingPathComponent("contracts.json"), encoding: .utf8)
        #expect(raw.contains("Договор D-001"))
        #expect(raw.contains("amendment"))
        #expect(raw.contains("work"))

        let loaded = try FileDeskStore(directory: folder).load()
        #expect(loaded.contracts == snapshot.contracts)
        #expect(loaded == snapshot)
    }

    @Test func missingContractsFileReadsAsEmptyAndIsCreatedOnSave() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = FileDeskStore(directory: folder)
        try store.save(.empty)
        try FileManager.default.removeItem(at: folder.appendingPathComponent("contracts.json"))
        #expect(try store.load().contracts.isEmpty)

        let model = DeskModel.opening(store: store)
        let id = try #require(model.addContract(title: "Договор D-020"))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("contracts.json").path))

        let reloaded = try FileDeskStore(directory: folder).load()
        #expect(reloaded.contracts.map(\.id) == [id])
        #expect(reloaded.contracts.first?.title == "Договор D-020")
    }

    @Test func contractsParticipantsNotArrayIsReadError() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileDeskStore(directory: folder).save(.empty)
        let url = folder.appendingPathComponent("contracts.json")
        let rootScalar = #"[{"id":"c-1","kind":"contract","title":"Договор","participants":"строка","children":[]}]"#
        try Data(rootScalar.utf8).write(to: url)
        var error = try #require(deskError { _ = try FileDeskStore(directory: folder).load() })
        #expect(error.description == "contracts.json: participants должны быть списком")

        let nestedScalar = #"[{"id":"c-1","kind":"contract","title":"Договор","children":[{"id":"c-2","kind":"amendment","title":"Доп","participants":{"id":"x"},"children":[]}]}]"#
        try Data(nestedScalar.utf8).write(to: url)
        error = try #require(deskError { _ = try FileDeskStore(directory: folder).load() })
        #expect(error.description == "contracts.json: participants должны быть списком")

        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(model.contracts.isEmpty)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }

    @Test func contractsArtifactsCheckedBeforeParticipants() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileDeskStore(directory: folder).save(.empty)
        let url = folder.appendingPathComponent("contracts.json")
        let bothBad = #"[{"id":"c-1","kind":"contract","title":"Договор","participants":"строка","artifacts":42,"children":[]}]"#
        try Data(bothBad.utf8).write(to: url)

        let error = try #require(deskError { _ = try FileDeskStore(directory: folder).load() })
        #expect(error.description == "contracts.json: artifacts должны быть списком")
    }

    private func deskError(_ body: () throws -> Void) -> DeskDataError? {
        do {
            try body()
            return nil
        } catch {
            return error as? DeskDataError
        }
    }

    @Test func brokenHierarchyInContractsFileIsReportedAsUnreadableStore() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileDeskStore(directory: folder).save(.empty)
        let bad = #"[{"id":"c-1","kind":"contract","title":"Договор","children":[{"id":"c-2","kind":"work","title":"Работа","children":[{"id":"c-3","kind":"work","title":"Работа внутри работы","children":[]}]}]}]"#
        try Data(bad.utf8).write(to: folder.appendingPathComponent("contracts.json"))
        let model = DeskModel.opening(store: FileDeskStore(directory: folder))
        #expect(model.contracts.isEmpty)
        #expect(model.storageNote?.contains("не прочитаны") == true)
    }
}
