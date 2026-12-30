import AvedoCore
import AvedoData
import Foundation
import Testing

struct UpdateNotesStoreTests {
    private func makeStore() throws -> (PendingUpdateNotesStore, URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-notes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (
            PendingUpdateNotesStore(
                fileURL: folder.appendingPathComponent(PendingUpdateNotesStore.fileName)
            ),
            folder
        )
    }

    @Test func savesAndLoadsNotes() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let notes = UpdateReleaseNotes(
            version: "0.4.0",
            text: "### English\nAutomatic updates.\n\n### Русский\nАвтообновление.",
            buildVersion: "8"
        )

        try store.save(notes)
        let loaded = try #require(store.load())
        #expect(loaded.version == "0.4.0")
        #expect(loaded.buildVersion == "8")
        #expect(loaded.body(languageCode: "ru").contains("Автообновление"))
        #expect(loaded.body(languageCode: "en").contains("Automatic updates"))
    }

    @Test func legacyFileWithoutBuildLoadsWithNoBuild() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        let legacy = #"{"text":"Текст","version":"0.4.0"}"#
        try Data(legacy.utf8).write(to: store.fileURL)

        let loaded = try #require(store.load())
        #expect(loaded.version == "0.4.0")
        #expect(loaded.buildVersion == nil)
    }

    @Test func missingOrBrokenFileGivesNoNotes() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(store.load() == nil)

        try Data("не json".utf8).write(to: store.fileURL)
        #expect(store.load() == nil)
    }

    @Test func fileIsWrittenWithOwnerOnlyPermissions() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        try store.save(UpdateReleaseNotes(version: "0.4.0", text: "Текст"))

        let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func fileFormatIsPrettySortedAndEndsWithNewline() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        try store.save(UpdateReleaseNotes(version: "0.4.0", text: "Текст", buildVersion: "8"))

        let raw = try String(contentsOf: store.fileURL, encoding: .utf8)
        let expected = """
        {
          "buildVersion" : "8",
          "text" : "Текст",
          "version" : "0.4.0"
        }

        """
        #expect(raw == expected)
    }

    @Test func saveFailureKeepsAvedoDataError() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-notes-broken-\(UUID().uuidString)")
        try Data("занято".utf8).write(to: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PendingUpdateNotesStore(
            fileURL: folder.appendingPathComponent(PendingUpdateNotesStore.fileName)
        )

        do {
            try store.save(UpdateReleaseNotes(version: "0.4.0", text: "Текст"))
            Issue.record("save должен был упасть")
        } catch let error as AvedoDataError {
            #expect(error.description == "не записаны заметки обновления")
        }
    }

    @Test func clearRemovesNotes() throws {
        let (store, folder) = try makeStore()
        defer { try? FileManager.default.removeItem(at: folder) }
        try store.save(UpdateReleaseNotes(version: "0.4.0", text: "Текст"))
        store.clear()
        #expect(store.load() == nil)
        store.clear()
    }
}
