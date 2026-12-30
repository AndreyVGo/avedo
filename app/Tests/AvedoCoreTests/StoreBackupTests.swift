import Foundation
import Testing
@testable import AvedoCore

struct StoreBackupPathTests {
    @Test func acceptsRelativeStorePaths() {
        #expect(StoreBackupPath.normalized("settings.json") == "settings.json")
        #expect(StoreBackupPath.normalized("tasks/T-1.md") == "tasks/T-1.md")
        #expect(StoreBackupPath.normalized("Заметки/план.md") == "Заметки/план.md")
        #expect(StoreBackupPath.normalizedArchiveEntry("Store/") == "Store")
        #expect(StoreBackupPath.normalizedArchiveEntry("Store/tasks/") == "Store/tasks")
    }

    @Test func rejectsZipSlipAndForeignPaths() {
        #expect(StoreBackupPath.normalized("../evil") == nil)
        #expect(StoreBackupPath.normalized("Store/../../evil") == nil)
        #expect(StoreBackupPath.normalized("/etc/passwd") == nil)
        #expect(StoreBackupPath.normalized("Store\\evil") == nil)
        #expect(StoreBackupPath.normalized("Store//evil") == nil)
        #expect(StoreBackupPath.normalized("./settings.json") == nil)
        #expect(StoreBackupPath.normalized("") == nil)
        #expect(StoreBackupPath.normalized("   ") == nil)
        #expect(StoreBackupPath.normalized("Store/\0evil") == nil)
    }

    @Test func excludesSecretsAndMetadata() {
        #expect(StoreBackupPath.isForbidden(".env"))
        #expect(StoreBackupPath.isForbidden("data/tasks/T-1.md"))
        #expect(!StoreBackupPath.isForbidden(".DS_Store"))
        #expect(StoreBackupPath.isMetadata(".DS_Store"))
        #expect(!StoreBackupPath.isMetadata(".env"))
        #expect(StoreBackupPath.isExcluded(".env"))
        #expect(StoreBackupPath.isExcluded(".env.local"))
        #expect(StoreBackupPath.isExcluded("data/tasks/T-1.md"))
        #expect(StoreBackupPath.isExcluded(".git/config"))
        #expect(StoreBackupPath.isExcluded("__MACOSX/Store/._settings.json"))
        #expect(StoreBackupPath.isExcluded("tasks/.DS_Store"))
        #expect(StoreBackupPath.isExcluded("tasks/._T-1.md"))
        #expect(!StoreBackupPath.isExcluded("tasks/T-1.md"))
        #expect(!StoreBackupPath.isExcluded("settings.json"))
    }
}

struct StoreBackupNamingTests {
    @Test func namesUseStableDateAndTimeZone() {
        let date = Date(timeIntervalSince1970: 0)
        let zone = TimeZone(secondsFromGMT: 0)!
        #expect(StoreBackupNaming.exportName(date: date, timeZone: zone) == "Avedo-1970-01-01.zip")
        #expect(
            StoreBackupNaming.safetyCopyName(date: date, timeZone: zone)
                == "Store-backup-1970-01-01-000000.zip"
        )
    }
}

struct StoreBackupManifestValidatorTests {
    private func file(_ path: String, bytes: Int = 1) -> StoreBackupFile {
        StoreBackupFile(path: path, bytes: bytes)
    }

    @Test func acceptsManifestWithSettingsMarker() {
        let manifest = StoreBackupManifest(
            createdAt: Date(timeIntervalSince1970: 0),
            files: [file("settings.json"), file("tasks/T-1.md", bytes: 10)]
        )
        #expect(StoreBackupManifestValidator.validate(manifest) == nil)
    }

    @Test func rejectsUnsupportedSchema() {
        let manifest = StoreBackupManifest(
            schemaVersion: 2,
            createdAt: Date(),
            files: [file("settings.json")]
        )
        #expect(StoreBackupManifestValidator.validate(manifest) == .unsupportedSchema(2))
    }

    @Test func rejectsEmptyManifestAndMissingMarker() {
        let empty = StoreBackupManifest(createdAt: Date(), files: [])
        #expect(StoreBackupManifestValidator.validate(empty) == .empty)

        let noMarker = StoreBackupManifest(createdAt: Date(), files: [file("tasks/T-1.md")])
        #expect(StoreBackupManifestValidator.validate(noMarker) == .missingMarker)
    }

    @Test func rejectsDuplicatesAndUnsafePaths() {
        let duplicate = StoreBackupManifest(
            createdAt: Date(),
            files: [file("settings.json"), file("settings.json")]
        )
        #expect(StoreBackupManifestValidator.validate(duplicate) == .duplicate("settings.json"))

        let traversal = StoreBackupManifest(
            createdAt: Date(),
            files: [file("settings.json"), file("../settings.json")]
        )
        #expect(StoreBackupManifestValidator.validate(traversal) == .unsafePath("../settings.json"))

        let secret = StoreBackupManifest(
            createdAt: Date(),
            files: [file("settings.json"), file(".env")]
        )
        #expect(StoreBackupManifestValidator.validate(secret) == .unsafePath(".env"))
    }

    @Test func rejectsNegativeSize() {
        let manifest = StoreBackupManifest(
            createdAt: Date(),
            files: [file("settings.json"), file("tasks/T-1.md", bytes: -1)]
        )
        #expect(StoreBackupManifestValidator.validate(manifest) == .negativeSize("tasks/T-1.md"))
    }
}

struct ZipEntryListTests {
    @Test func readsCentralDirectoryNames() throws {
        let names = ["manifest.json", "Store/", "Store/settings.json", "../evil"]
        let data = makeZipData(names: names)
        #expect(ZipEntryList.names(in: data) == names)
    }

    @Test func marksUnixSymlinkEntries() throws {
        let data = makeZipData(names: ["manifest.json"], external: 0xA1FF_0000)
        let entry = try #require(ZipEntryList.entries(in: data)?.first)
        #expect(entry.name == "manifest.json")
        #expect(entry.isSymlink)
    }

    @Test func rejectsMalformedAndZip64Archives() {
        #expect(ZipEntryList.names(in: Data()) == nil)
        #expect(ZipEntryList.names(in: Data("not a zip".utf8)) == nil)

        var zip64 = makeZipData(names: ["manifest.json"])
        // Подменяем total entries на 0xFFFF, как в ZIP64.
        let eocd = zip64.count - 22
        zip64[eocd + 10] = 0xFF
        zip64[eocd + 11] = 0xFF
        #expect(ZipEntryList.names(in: zip64) == nil)
    }

    private func makeZipData(names: [String], external: UInt32 = 0) -> Data {
        var central = Data()
        for name in names {
            append(UInt32(0x0201_4B50), to: &central)
            central.append(Data(repeating: 0, count: 24))
            let nameData = Data(name.utf8)
            append(UInt16(nameData.count), to: &central)
            append(UInt16(0), to: &central)
            append(UInt16(0), to: &central)
            append(UInt16(0), to: &central)
            append(UInt16(0), to: &central)
            append(external, to: &central)
            append(UInt32(0), to: &central)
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
}
