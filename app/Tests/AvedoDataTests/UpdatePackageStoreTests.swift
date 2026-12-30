import AvedoCore
import AvedoData
import Foundation
import Testing

struct UpdatePackageStoreTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-package-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func makePackage(version: String = "0.4.0", build: String = "7") -> CachedUpdatePackage {
        CachedUpdatePackage(
            shortVersion: version,
            buildVersion: build,
            minimumSystemVersion: "13.0",
            hardwareRequirements: "arm64",
            contentLength: 5,
            edSignature: "signature",
            archiveName: "update-\(version)-\(build).zip",
            notes: "### English\nNotes."
        )
    }

    @Test func savesArchiveAndMetadata() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("download.zip")
        try Data("архив".utf8).write(to: source)
        let store = PendingUpdatePackageStore(directory: folder.appendingPathComponent("updates"))

        try store.save(makePackage(), archiveAt: source)
        let loaded = try #require(store.load())
        #expect(loaded.package == makePackage())
        #expect(try Data(contentsOf: loaded.archiveURL) == Data("архив".utf8))

        let attributes = try FileManager.default.attributesOfItem(atPath: store.metadataURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        let raw = try String(contentsOf: store.metadataURL, encoding: .utf8)
        let expected = """
        {
          "archiveName" : "update-0.4.0-7.zip",
          "buildVersion" : "7",
          "contentLength" : 5,
          "edSignature" : "signature",
          "hardwareRequirements" : "arm64",
          "minimumSystemVersion" : "13.0",
          "notes" : "### English\\nNotes.",
          "shortVersion" : "0.4.0"
        }

        """
        #expect(raw == expected)
    }

    @Test func newerArchiveReplacesOldOne() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PendingUpdatePackageStore(directory: folder.appendingPathComponent("updates"))
        let first = folder.appendingPathComponent("first.zip")
        let second = folder.appendingPathComponent("second.zip")
        try Data("one".utf8).write(to: first)
        try Data("two".utf8).write(to: second)

        try store.save(makePackage(build: "7"), archiveAt: first)
        try store.save(makePackage(build: "8"), archiveAt: second)

        let loaded = try #require(store.load())
        #expect(loaded.package.buildVersion == "8")
        let files = try FileManager.default.contentsOfDirectory(atPath: store.directory.path)
        #expect(files.filter { $0.hasPrefix("update-") } == ["update-0.4.0-8.zip"])
    }

    @Test func missingOrBrokenMetadataGivesNothing() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PendingUpdatePackageStore(directory: folder.appendingPathComponent("updates"))
        #expect(store.load() == nil)

        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try Data("не json".utf8).write(to: store.metadataURL)
        #expect(store.load() == nil)
    }

    @Test func clearRemovesArchiveAndMetadata() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("download.zip")
        try Data("архив".utf8).write(to: source)
        let store = PendingUpdatePackageStore(directory: folder.appendingPathComponent("updates"))
        try store.save(makePackage(), archiveAt: source)
        store.clear()
        #expect(store.load() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.metadataURL.path))
        store.clear()
    }
}
