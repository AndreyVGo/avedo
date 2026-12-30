import AvedoCore
import AvedoData
import Foundation
import Testing

struct StoreBackupServiceTests {
    private let fixedDate = Date(timeIntervalSince1970: 0)

    @Test func exportWritesManifestAndStoreWithoutSecrets() throws {
        let store = try makeStore()
        try "secret".write(to: store.appendingPathComponent(".env"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(
            at: store.appendingPathComponent("data"),
            withIntermediateDirectories: true
        )
        try "foreign".write(
            to: store.appendingPathComponent("data/foreign.md"),
            atomically: true,
            encoding: .utf8
        )
        try ".DS_Store".write(
            to: store.appendingPathComponent("tasks/.DS_Store"),
            atomically: true,
            encoding: .utf8
        )

        let destination = try makeFolder("backup-export").appendingPathComponent("Avedo")
        let service = StoreBackupService(now: { fixedDate }, appVersion: "test")
        let result = try service.export(store: store, to: destination)

        #expect(result.archiveURL.lastPathComponent == "Avedo.zip")
        #expect(result.fileCount == 6)
        #expect(result.byteCount > 0)
        #expect(FileManager.default.fileExists(atPath: result.archiveURL.path))

        let data = try Data(contentsOf: result.archiveURL, options: .mappedIfSafe)
        let names = try #require(ZipEntryList.names(in: data))
        #expect(names.contains("manifest.json"))
        #expect(names.contains("Store/settings.json"))
        #expect(names.contains("Store/tasks/T-1.md"))
        #expect(!names.contains { $0.contains(".env") })
        #expect(!names.contains { $0.hasPrefix("Store/data/") })
        #expect(!names.contains { $0.contains(".DS_Store") })

        let manifest = try readManifest(from: result.archiveURL)
        #expect(manifest.schemaVersion == StoreBackupSchema.version)
        #expect(manifest.appVersion == "test")
        #expect(manifest.files.map(\.path) == [
            "companies.json",
            "contracts.json",
            "people.json",
            "settings.json",
            "tasks/T-1.md",
            "tree.json",
        ])
    }

    @Test func exportRejectsEmptyStoreAndDoesNotWriteArchive() throws {
        let store = try makeFolder("empty-store")
        let destination = try makeFolder("empty-output").appendingPathComponent("copy.zip")
        let service = StoreBackupService(now: { fixedDate })

        #expect(throws: StoreBackupError.storeEmpty) {
            try service.export(store: store, to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func exportRejectsDestinationInsideStore() throws {
        let store = try makeStore()
        let destination = store.appendingPathComponent("copy.zip")
        let service = StoreBackupService(now: { fixedDate })

        #expect(throws: StoreBackupError.destinationInsideStore) {
            try service.export(store: store, to: destination)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func restoreReplacesStoreAndKeepsSafetyCopy() throws {
        let store = try makeStore()
        let archive = try makeFolder("restore-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        try #"{"section":"two"}"#.write(
            to: store.appendingPathComponent("settings.json"),
            atomically: true,
            encoding: .utf8
        )
        try FileManager.default.removeItem(at: store.appendingPathComponent("tasks/T-1.md"))
        try "second".write(
            to: store.appendingPathComponent("tasks/T-2.md"),
            atomically: true,
            encoding: .utf8
        )

        let result = try service.restore(from: archive, to: store)
        #expect(result.fileCount == 6)
        let settings = try String(contentsOf: store.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(settings.contains("section"))
        #expect(!settings.contains("two"))
        #expect(FileManager.default.fileExists(atPath: store.appendingPathComponent("tasks/T-1.md").path))
        #expect(!FileManager.default.fileExists(atPath: store.appendingPathComponent("tasks/T-2.md").path))

        let safety = try #require(result.safetyArchiveURL)
        #expect(safety.lastPathComponent.hasPrefix("Store-backup-"))
        #expect(safety.deletingLastPathComponent().standardizedFileURL == store.deletingLastPathComponent().standardizedFileURL)
        let safetyFolder = try extract(safety)
        let safetySettings = try String(
            contentsOf: safetyFolder.appendingPathComponent("Store/settings.json"),
            encoding: .utf8
        )
        #expect(safetySettings.contains("two"))
        #expect(FileManager.default.fileExists(atPath: safetyFolder.appendingPathComponent("Store/tasks/T-2.md").path))

        let loaded = try FileAvedoStore(directory: store).load()
        #expect(loaded.cards.count == 1)
    }

    @Test func restoreToMissingStoreCreatesItWithoutSafetyCopy() throws {
        let source = try makeStore()
        let archive = try makeFolder("missing-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: source, to: archive)

        let target = try makeFolder("missing-target").appendingPathComponent("Store")
        let result = try service.restore(from: archive, to: target)

        #expect(FileManager.default.fileExists(atPath: target.appendingPathComponent("settings.json").path))
        #expect(result.safetyArchiveURL == nil)
        #expect(try FileAvedoStore(directory: target).load().cards.count == 1)
    }

    @Test func restoreRejectsExtraFilesAndLeavesCurrentStore() throws {
        let store = try makeStore()
        let archive = try makeFolder("extra-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        let folder = try extract(archive)
        try "foreign".write(
            to: folder.appendingPathComponent("Store/extra.txt"),
            atomically: true,
            encoding: .utf8
        )
        let badArchive = try zip(folder)

        try "current".write(
            to: store.appendingPathComponent("settings.json"),
            atomically: true,
            encoding: .utf8
        )
        #expect(throws: StoreBackupError.fileListMismatch(missing: [], extra: ["extra.txt"])) {
            try service.restore(from: badArchive, to: store)
        }
        let settings = try String(contentsOf: store.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(settings == "current")
        let parent = try FileManager.default.contentsOfDirectory(atPath: store.deletingLastPathComponent().path)
        #expect(!parent.contains { $0.hasPrefix("Store-backup-") })
    }

    @Test func restoreAcceptsArchiveWithTopLevelFolder() throws {
        let store = try makeStore()
        let archive = try makeFolder("folder-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        let extracted = try extract(archive)
        let parent = try makeFolder("folder-archive")
        let folder = parent.appendingPathComponent("Avedo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.moveItem(
            at: extracted.appendingPathComponent("manifest.json"),
            to: folder.appendingPathComponent("manifest.json")
        )
        try FileManager.default.moveItem(
            at: extracted.appendingPathComponent("Store"),
            to: folder.appendingPathComponent("Store")
        )
        let nested = parent.appendingPathComponent("nested.zip")
        try runDitto(["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, nested.path])

        let target = try makeFolder("folder-target").appendingPathComponent("Store")
        _ = try service.restore(from: nested, to: target)
        #expect(try FileAvedoStore(directory: target).load().cards.count == 1)
    }

    @Test func restoreHandlesStoreFileNamedManifest() throws {
        let store = try makeStore()
        try "store manifest".write(
            to: store.appendingPathComponent("manifest.json"),
            atomically: true,
            encoding: .utf8
        )
        let archive = try makeFolder("manifest-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        let target = try makeFolder("manifest-target").appendingPathComponent("Store")
        let result = try service.restore(from: archive, to: target)
        #expect(result.fileCount == 7)
        let content = try String(
            contentsOf: target.appendingPathComponent("manifest.json"),
            encoding: .utf8
        )
        #expect(content == "store manifest")
        #expect(try FileAvedoStore(directory: target).load().cards.count == 1)
    }

    @Test func restoreRejectsSecretsInsideStore() throws {
        let store = try makeStore()
        let archive = try makeFolder("secret-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        let folder = try extract(archive)
        try "secret".write(
            to: folder.appendingPathComponent("Store/.env"),
            atomically: true,
            encoding: .utf8
        )
        let badArchive = try zip(folder)

        do {
            _ = try service.restore(from: badArchive, to: store)
            Issue.record("ожидалась ошибка секретного файла")
        } catch let error as StoreBackupError {
            guard case .unsupportedEntry(".env") = error else {
                Issue.record("неверная ошибка: \(error)")
                return
            }
        } catch {
            Issue.record("неверная ошибка: \(error)")
        }
        #expect(FileManager.default.fileExists(atPath: store.appendingPathComponent("settings.json").path))
    }

    @Test func restoreRejectsUnreadableStore() throws {
        let store = try makeStore()
        let archive = try makeFolder("invalid-source").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { fixedDate })
        _ = try service.export(store: store, to: archive)

        let folder = try extract(archive)
        let invalid = Data("{ not json".utf8)
        try invalid.write(to: folder.appendingPathComponent("Store/settings.json"))
        let manifestURL = folder.appendingPathComponent("manifest.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var manifest = try decoder.decode(StoreBackupManifest.self, from: Data(contentsOf: manifestURL))
        if let index = manifest.files.firstIndex(where: { $0.path == "settings.json" }) {
            manifest.files[index].bytes = invalid.count
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(manifest).write(to: manifestURL)
        let badArchive = try zip(folder)

        do {
            _ = try service.restore(from: badArchive, to: store)
            Issue.record("ожидалась ошибка нечитаемого Store")
        } catch let error as StoreBackupError {
            guard case .invalidStore = error else {
                Issue.record("неверная ошибка: \(error)")
                return
            }
        } catch {
            Issue.record("неверная ошибка: \(error)")
        }
    }

    @Test func restoreRejectsZipSlipBeforeExtraction() throws {
        let store = try makeStore()
        let archive = try makeFolder("slip-source").appendingPathComponent("bad.zip")
        let data = makeZipData(names: ["manifest.json", "Store/settings.json", "../evil"])
        try data.write(to: archive)
        let service = StoreBackupService(now: { fixedDate })

        #expect(throws: StoreBackupError.unsafePath("../evil")) {
            try service.restore(from: archive, to: store)
        }
        #expect(FileManager.default.fileExists(atPath: store.appendingPathComponent("settings.json").path))
    }

    @Test func restoreRejectsNonZip() throws {
        let store = try makeStore()
        let archive = try makeFolder("not-zip").appendingPathComponent("bad.zip")
        try Data("not a zip".utf8).write(to: archive)
        let service = StoreBackupService(now: { fixedDate })

        #expect(throws: StoreBackupError.notAZip) {
            try service.restore(from: archive, to: store)
        }
    }
}

@MainActor
struct StoreBackupModelReloadTests {
    @Test func reloadFromStoreReplacesDataAndUnlocksWriting() throws {
        let folder = try makeFolder("model-store")
        var first = AvedoSnapshot.empty
        first.cards = [WorkCard(id: "T-1", title: "Первая", column: .new, quadrant: 1)]
        try FileAvedoStore(directory: folder).save(first)
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.map(\.title) == ["Первая"])

        let other = try makeFolder("model-other")
        var second = AvedoSnapshot.empty
        second.cards = [WorkCard(id: "T-2", title: "Вторая", column: .back, quadrant: 2)]
        try FileAvedoStore(directory: other).save(second)
        let archive = try makeFolder("model-backup").appendingPathComponent("backup.zip")
        let service = StoreBackupService(now: { Date(timeIntervalSince1970: 0) })
        _ = try service.export(store: other, to: archive)

        model.beginStoreRestore()
        _ = try service.restore(from: archive, to: folder)
        #expect(model.storeRestoreInProgress)
        #expect(model.reloadFromStore())
        model.finishStoreRestore()
        #expect(!model.storeRestoreInProgress)
        #expect(model.cards.map(\.title) == ["Вторая"])

        model.show(section: .tasks)
        let reloaded = try FileAvedoStore(directory: folder).load()
        #expect(reloaded.settings.place.section == .tasks)
        #expect(reloaded.cards.map(\.title) == ["Вторая"])
    }
}

// MARK: - Помощники

private func makeStore() throws -> URL {
    let parent = try makeFolder("backup-case")
    let store = parent.appendingPathComponent("Store", isDirectory: true)
    var snapshot = AvedoSnapshot.empty
    snapshot.cards = [WorkCard(id: "T-1", title: "Задача", column: .new, quadrant: 1)]
    try FileAvedoStore(directory: store).save(snapshot)
    return store
}

private func readManifest(from archive: URL) throws -> StoreBackupManifest {
    let folder = try extract(archive)
    let data = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(StoreBackupManifest.self, from: data)
}

private func extract(_ archive: URL) throws -> URL {
    let folder = try makeFolder("extract")
    try runDitto(["-x", "-k", archive.path, folder.path])
    return folder
}

private func zip(_ folder: URL) throws -> URL {
    let archive = try makeFolder("zip").appendingPathComponent("copy.zip")
    try runDitto(["-c", "-k", "--sequesterRsrc", folder.path, archive.path])
    return archive
}

private struct ZipToolError: Error {
    let status: Int32
}

private func runDitto(_ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    process.arguments = arguments
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw ZipToolError(status: process.terminationStatus)
    }
}

private func makeZipData(names: [String]) -> Data {
    var central = Data()
    for name in names {
        append(UInt32(0x0201_4B50), to: &central)
        central.append(Data(repeating: 0, count: 24))
        let nameData = Data(name.utf8)
        append(UInt16(nameData.count), to: &central)
        append(UInt16(0), to: &central)
        append(UInt16(0), to: &central)
        central.append(Data(repeating: 0, count: 12))
        central.append(nameData)
    }
    var data = central
    append(UInt32(0x0605_4B50), to: &data)
    append(UInt16(0), to: &data)
    append(UInt16(0), to: &data)
    append(UInt16(names.count), to: &data)
    append(UInt16(names.count), to: &data)
    append(UInt32(central.count), to: &data)
    append(UInt32(0), to: &data)
    append(UInt16(0), to: &data)
    return data
}

private func append(_ value: UInt16, to data: inout Data) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
}

private func append(_ value: UInt32, to data: inout Data) {
    data.append(UInt8(value & 0xFF))
    data.append(UInt8((value >> 8) & 0xFF))
    data.append(UInt8((value >> 16) & 0xFF))
    data.append(UInt8((value >> 24) & 0xFF))
}
