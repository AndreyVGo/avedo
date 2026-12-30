import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct StoreBootstrapTests {
    @Test func defaultStoreDirectoryIsInApplicationSupport() {
        let path = FileAvedoStore.defaultStoreDirectory.standardizedFileURL.path
        #expect(path.hasSuffix("/Library/Application Support/Avedo/Store"))
    }

    @Test func missingPointerBootstrapsAnEmptyDefaultStore() throws {
        let sandbox = try makeFolder("bootstrap")
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let executable = sandbox.appendingPathComponent("Avedo.app/Contents/MacOS/Avedo")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("binary".utf8).write(to: executable)
        let pointer = sandbox.appendingPathComponent("store-path")
        let defaultStore = sandbox.appendingPathComponent("Application Support/Avedo/Store", isDirectory: true)

        let resolved = try #require(FileAvedoStore.resolve(
            arguments: [],
            executable: executable,
            pointer: pointer,
            defaultStore: defaultStore
        ))
        #expect(resolved.standardizedFileURL.path == defaultStore.standardizedFileURL.path)

        let manager = FileManager.default
        for name in ["settings.json", "tree.json", "people.json", "companies.json", "contracts.json"] {
            #expect(manager.fileExists(atPath: defaultStore.appendingPathComponent(name).path))
        }
        #expect(!manager.fileExists(atPath: defaultStore.appendingPathComponent("rates.json").path))
        var isDirectory: ObjCBool = false
        #expect(manager.fileExists(atPath: defaultStore.appendingPathComponent("tasks").path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)
        #expect(manager.fileExists(atPath: defaultStore.appendingPathComponent("decisions").path, isDirectory: &isDirectory))
        #expect(isDirectory.boolValue)

        let loaded = try FileAvedoStore(directory: resolved).load()
        #expect(loaded.cards.isEmpty)
        #expect(loaded.decisions.isEmpty)
        #expect(loaded.tree.isEmpty)
        #expect(loaded.people.isEmpty)
        #expect(loaded.companies.isEmpty)
        #expect(loaded.contracts.isEmpty)
        #expect(loaded.settings.place.section == .today)
        #expect(loaded.settings.place.taskLayout == .board)

        let model = AvedoModel.opening(store: FileAvedoStore(directory: resolved))
        #expect(model.storageNote == nil)
        #expect(model.cards.isEmpty)
    }

    @Test func bootstrapDoesNotOverwriteExistingFiles() throws {
        let folder = try makeFolder("bootstrap-keep")
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = #"{"expanded":[],"section":"tasks","showClosed":false,"showManage":true,"showProject":true,"taskLayout":"matrix"}"#
        try Data(settings.utf8).write(to: folder.appendingPathComponent("settings.json"))
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("tasks"),
            withIntermediateDirectories: true
        )
        try Data("""
        ---
        id: T-1
        order: 0
        column: new
        quadrant: 1
        ---

        Своя задача
        """.utf8).write(to: folder.appendingPathComponent("tasks/T-1.md"))

        let created = try FileAvedoStore.bootstrapEmptyStore(at: folder)
        #expect(created)
        let saved = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(saved == settings)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("rates.json").path))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.settings.place.section == .tasks)
        #expect(loaded.settings.place.taskLayout == .matrix)
        #expect(loaded.cards.map(\.id) == ["T-1"])
    }

    @Test func explicitStoreArgumentCreatesAnEmptyStoreWhenFolderIsNew() throws {
        let sandbox = try makeFolder("bootstrap-explicit")
        defer { try? FileManager.default.removeItem(at: sandbox) }
        let store = sandbox.appendingPathComponent("new-store", isDirectory: true)

        let resolved = try #require(FileAvedoStore.resolve(arguments: ["--store", store.path], executable: sandbox))
        #expect(resolved.standardizedFileURL.path == store.standardizedFileURL.path)
        let loaded = try FileAvedoStore(directory: resolved).load()
        #expect(loaded.cards.isEmpty)
        #expect(loaded.settings.place.section == .today)
        #expect(loaded.settings.place.taskLayout == .board)
    }

    @Test func bootstrapIsIdempotent() throws {
        let folder = try makeFolder("bootstrap-repeat")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try FileAvedoStore.bootstrapEmptyStore(at: folder))
        #expect(try !FileAvedoStore.bootstrapEmptyStore(at: folder))
    }
}
