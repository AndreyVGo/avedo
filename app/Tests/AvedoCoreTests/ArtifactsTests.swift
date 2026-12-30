import Foundation
import Testing
@testable import AvedoCore

private func makeTempDir(_ label: String = "artifacts") throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("desk-\(label)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func resolvedPath(_ url: URL) -> String {
    url.resolvingSymlinksInPath().standardizedFileURL.path
}

private func resolvedPath(_ path: String) -> String {
    URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
}

struct ArtifactsTests {
    // MARK: - ArtifactLink

    @Test func linkKeyPercentRoundtrip() {
        let original = ArtifactLink(id: "артефакт 1|%20/файл", title: "Отчёт за март")
        #expect(original.key.contains("%"))
        #expect(!original.key.contains(" "))
        #expect(!original.key.contains("|"))
        let restored = ArtifactLink(key: original.key, title: original.title)
        #expect(restored == original)
        #expect(restored?.id == original.id)
    }

    @Test func linkKeyRejectsEmptyAndBroken() {
        #expect(ArtifactLink(key: "", title: "x") == nil)
        #expect(ArtifactLink(key: "   ", title: "x") == nil)
        #expect(ArtifactLink(key: "%ZZ", title: "x") == nil)
    }

    @Test func linkLineFallsBackToIDAndCodable() throws {
        let emptyTitle = ArtifactLink(id: "abc", title: "  ")
        #expect(emptyTitle.line == "abc")
        let full = ArtifactLink(id: "abc", title: "Договор")
        #expect(full.line == "Договор")
        let data = try JSONEncoder().encode(full)
        let decoded = try JSONDecoder().decode(ArtifactLink.self, from: data)
        #expect(decoded == full)
        #expect(!String(data: data, encoding: .utf8)!.contains("/"))
    }

    // MARK: - ArtifactsMap: load/save

    @Test func loadMissingCorruptOrNoURLIsEmpty() throws {
        #expect(ArtifactsMap.load(from: nil).entries.isEmpty)
        let dir = try makeTempDir("load")
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("missing.json")
        #expect(ArtifactsMap.load(from: missing).entries.isEmpty)
        let corrupt = dir.appendingPathComponent("corrupt.json")
        try Data("{ это не json".utf8).write(to: corrupt)
        #expect(ArtifactsMap.load(from: corrupt).entries.isEmpty)
        let empty = dir.appendingPathComponent("empty.json")
        try Data().write(to: empty)
        #expect(ArtifactsMap.load(from: empty).entries.isEmpty)
    }

    @Test func saveIsAtomicWithOwnerOnlyPermissionsAndRoundtrips() throws {
        let dir = try makeTempDir("save")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = dir.appendingPathComponent("nested/artifacts.json")
        var map = ArtifactsMap()
        let record = ArtifactRecord(
            id: "id-1",
            title: "Договор",
            path: "/tmp/пример.pdf",
            bookmark: Data([1, 2, 3, 4]),
            kind: "com.adobe.pdf",
            size: 1024,
            modified: 1_700_000_000,
            added: 1_700_000_100
        )
        map.entries[record.id] = record
        #expect(map.save(to: store))
        #expect(FileManager.default.fileExists(atPath: store.path))
        let attributes = try FileManager.default.attributesOfItem(atPath: store.path)
        let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue
        #expect(permissions == 0o600)
        // Атомарная запись не оставляет временных файлов рядом.
        let siblings = try FileManager.default.contentsOfDirectory(atPath: store.deletingLastPathComponent().path)
        #expect(siblings == ["artifacts.json"])
        let loaded = ArtifactsMap.load(from: store)
        #expect(loaded == map)
        let json = try String(contentsOf: store, encoding: .utf8)
        #expect(json.contains("\"bookmark\""))
        // Повторная запись поверх валидна.
        map.entries.removeAll()
        #expect(map.save(to: store))
        #expect(ArtifactsMap.load(from: store).entries.isEmpty)
    }

    @Test func saveWithoutURLIsNoOp() {
        var map = ArtifactsMap()
        map.entries["x"] = ArtifactRecord(id: "x", title: "x", path: "/tmp/x", added: 1)
        #expect(map.save(to: nil) == false)
        #expect(!map.entries.isEmpty)
    }

    // MARK: - ArtifactsMap: add / dedup

    @Test func addFileCapturesMetadataAndCyrillicTitle() throws {
        let dir = try makeTempDir("add")
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Документы стол", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("Отчёт за март (копия).txt")
        try Data("привет".utf8).write(to: file)

        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        #expect(record.title == "Отчёт за март (копия).txt")
        #expect(record.path == file.standardizedFileURL.path)
        #expect(record.size == 12)
        #expect(record.kind == "public.plain-text")
        #expect(record.modified != nil)
        #expect(record.added > 0)
        #expect(record.bookmark?.isEmpty == false)
        #expect(map.entries.count == 1)
        #expect(map.entries[record.id] == record)
    }

    @Test func addFolderHasFolderKindAndNoSize() throws {
        let dir = try makeTempDir("folder")
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("Папка с пробелом", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var map = ArtifactsMap()
        let addedRecord = map.add(url: folder)
        let record = try #require(addedRecord)
        #expect(record.title == "Папка с пробелом")
        #expect(record.kind == "public.folder")
        #expect(record.size == nil)
        #expect(record.bookmark?.isEmpty == false)
        #expect(map.resolve(id: record.id).map(resolvedPath) == resolvedPath(folder))
    }

    @Test func addNonexistentIsNil() throws {
        let dir = try makeTempDir("missing")
        defer { try? FileManager.default.removeItem(at: dir) }
        var map = ArtifactsMap()
        let missingFile = map.add(url: dir.appendingPathComponent("нет-файла.txt"))
        let missingFolder = map.add(url: dir.appendingPathComponent("нет-папки", isDirectory: true))
        #expect(missingFile == nil)
        #expect(missingFolder == nil)
        #expect(map.entries.isEmpty)
    }

    @Test func addDeduplicatesSamePathAndKeepsID() throws {
        let dir = try makeTempDir("dedup")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("файл.txt")
        try Data("one".utf8).write(to: file)

        var map = ArtifactsMap()
        let addedFirst = map.add(url: file)
        let first = try #require(addedFirst)
        let samePath = URL(fileURLWithPath: dir.path + "/./sub/../файл.txt")
        let addedSecond = map.add(url: samePath)
        let second = try #require(addedSecond)
        #expect(second.id == first.id)
        #expect(map.entries.count == 1)

        try Data("longer text".utf8).write(to: file)
        let addedThird = map.add(url: file)
        let third = try #require(addedThird)
        #expect(third.id == first.id)
        #expect(third.size == 11)
        #expect(map.entries.count == 1)
        #expect(third.added == first.added)
    }

    @Test func addDeduplicatesSymlinkByResourceIdentity() throws {
        let dir = try makeTempDir("symlink")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("настоящий.txt")
        try Data("data".utf8).write(to: file)
        let link = dir.appendingPathComponent("ссылка.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)

        var map = ArtifactsMap()
        let addedFirst = map.add(url: file)
        let first = try #require(addedFirst)
        let addedSecond = map.add(url: link)
        let second = try #require(addedSecond)
        #expect(second.id == first.id)
        #expect(map.entries.count == 1)
        #expect(second.path == first.path)
        #expect(second.title == first.title)
        #expect(map.artifact(for: link)?.id == first.id)
        #expect(map.artifact(for: file)?.id == first.id)
    }

    @Test func addURLsSkipsMissing() throws {
        let dir = try makeTempDir("urls")
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("a.txt")
        let b = dir.appendingPathComponent("b.txt")
        try Data("a".utf8).write(to: a)
        try Data("bb".utf8).write(to: b)

        var map = ArtifactsMap()
        let records = map.add(urls: [a, dir.appendingPathComponent("нет.txt"), b])
        #expect(records.count == 2)
        #expect(map.entries.count == 2)
        #expect(Set(records.map(\.title)) == ["a.txt", "b.txt"])
    }

    // MARK: - remove / resolve / refresh

    @Test func removeDeletesEntry() throws {
        let dir = try makeTempDir("remove")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("c.txt")
        try Data("c".utf8).write(to: file)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        let removed = map.remove(id: record.id)
        #expect(removed == record)
        #expect(map.entries.isEmpty)
        let missing = map.remove(id: record.id)
        #expect(missing == nil)
        #expect(map.resolve(id: record.id) == nil)
    }

    @Test func resolveFindsFileAndReturnsNilAfterDeletion() throws {
        let dir = try makeTempDir("resolve")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Договор.pdf")
        try Data("pdf".utf8).write(to: file)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        let found = try #require(map.resolve(id: record.id))
        #expect(resolvedPath(found) == resolvedPath(file))

        // Без закладки резолв идёт по пути.
        map.entries[record.id]?.bookmark = nil
        let byPath = try #require(map.resolve(id: record.id))
        #expect(resolvedPath(byPath) == resolvedPath(file))

        try FileManager.default.removeItem(at: file)
        #expect(map.resolve(id: record.id) == nil)
        #expect(map.resolve(id: "нет-такого") == nil)
    }

    @Test func bookmarkSurvivesRename() throws {
        let dir = try makeTempDir("rename")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("старое имя.txt")
        try Data("move me".utf8).write(to: file)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        #expect(record.bookmark?.isEmpty == false)

        let moved = dir.appendingPathComponent("новое имя.txt")
        try FileManager.default.moveItem(at: file, to: moved)

        let resolved = try #require(map.resolve(id: record.id))
        #expect(resolvedPath(resolved) == resolvedPath(moved))
    }

    @Test func refreshUpdatesPathTitleSizeAndModifiedAfterRename() throws {
        let dir = try makeTempDir("refresh")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("черновик.txt")
        try Data("old".utf8).write(to: file)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)

        let moved = dir.appendingPathComponent("финал.txt")
        try FileManager.default.moveItem(at: file, to: moved)
        try Data("new content!".utf8).write(to: moved)
        let stamp = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: moved.path)

        let refreshedValue = map.refresh(id: record.id)

        let refreshed = try #require(refreshedValue)
        #expect(refreshed.id == record.id)
        #expect(refreshed.added == record.added)
        #expect(resolvedPath(refreshed.path) == resolvedPath(moved))
        #expect(refreshed.title == "финал.txt")
        #expect(refreshed.size == 12)
        #expect(refreshed.modified == 1_700_000_000)
        #expect(map.entries[record.id] == refreshed)
    }

    @Test func refreshAfterDeleteIsNilAndKeepsEntry() throws {
        let dir = try makeTempDir("refresh-delete")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("исчезнет.txt")
        try Data("x".utf8).write(to: file)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        try FileManager.default.removeItem(at: file)
        let gone = map.refresh(id: record.id)
        let unknown = map.refresh(id: "нет-такого")
        #expect(gone == nil)
        #expect(unknown == nil)
        #expect(map.record(id: record.id) != nil)
    }

    @Test func refreshDirectoryAfterRename() throws {
        let dir = try makeTempDir("refresh-dir")
        defer { try? FileManager.default.removeItem(at: dir) }
        let folder = dir.appendingPathComponent("папка-1", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var map = ArtifactsMap()
        let addedRecord = map.add(url: folder)
        let record = try #require(addedRecord)
        let moved = dir.appendingPathComponent("папка-2", isDirectory: true)
        try FileManager.default.moveItem(at: folder, to: moved)
        let refreshedValue = map.refresh(id: record.id)
        let refreshed = try #require(refreshedValue)
        #expect(refreshed.kind == "public.folder")
        #expect(refreshed.title == "папка-2")
        #expect(resolvedPath(refreshed.path) == resolvedPath(moved))
    }

    @Test func saveLoadPreservesBookmarkResolution() throws {
        let dir = try makeTempDir("persist")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("файл.txt")
        try Data("keep".utf8).write(to: file)
        let store = dir.appendingPathComponent("artifacts.json")
        var map = ArtifactsMap()
        let addedRecord = map.add(url: file)
        let record = try #require(addedRecord)
        #expect(map.save(to: store))

        var loaded = ArtifactsMap.load(from: store)
        #expect(loaded == map)
        let moved = dir.appendingPathComponent("перенесён.txt")
        try FileManager.default.moveItem(at: file, to: moved)
        let resolved = try #require(loaded.resolve(id: record.id))
        #expect(resolvedPath(resolved) == resolvedPath(moved))
        // Без закладки старый путь уже не существует — nil.
        loaded.entries[record.id]?.bookmark = nil
        #expect(loaded.resolve(id: record.id) == nil)
    }

    // MARK: - all / recent

    @Test func allAndRecentAreSortedByAddedDescending() {
        func record(_ id: String, added: Double, modified: Double?) -> ArtifactRecord {
            ArtifactRecord(
                id: id,
                title: id,
                path: "/tmp/\(id)",
                modified: modified,
                added: added
            )
        }
        let map = ArtifactsMap(entries: [
            "a": record("a", added: 100, modified: nil),
            "b": record("b", added: 300, modified: 50),
            "c": record("c", added: 200, modified: 400),
            "d": record("d", added: 200, modified: 500)
        ])
        #expect(map.all().map(\.id) == ["b", "d", "c", "a"])
        #expect(map.recent(limit: 2).map(\.id) == ["b", "d"])
        #expect(map.recent(limit: 0).isEmpty)
        #expect(map.recent(limit: 10).count == 4)
    }

    // MARK: - ArtifactSearchHit

    @Test func searchHitIDIsPathAndNameDefaultsToLastComponent() {
        let hit = ArtifactSearchHit(path: "/Users/test/Documents/Отчёт.pdf", kind: "com.adobe.pdf", size: 10)
        #expect(hit.id == "/Users/test/Documents/Отчёт.pdf")
        #expect(hit.url.path == hit.path)
        #expect(hit.name == "Отчёт.pdf")
        let byURL = ArtifactSearchHit(url: URL(fileURLWithPath: "/Users/test/Договор.docx"))
        #expect(byURL.name == "Договор.docx")
        #expect(byURL.id == byURL.url.path)
    }
}
