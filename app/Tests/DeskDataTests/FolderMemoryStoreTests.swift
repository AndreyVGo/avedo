import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct FolderMemoryStoreTests {
    @Test func searchReadsPersonalAndSkipsMainHiddenAndEscape() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let store = FolderMemoryStore(root: fixture.personal)
        let hits = try store.search(query: "трекер")
        #expect(hits.map(\.title) == ["Трекер"])
        #expect(hits.first?.id == "notes/tracker.md")
        #expect(try store.search(query: "тайноеслово").isEmpty)
        #expect(try store.search(query: "чужой проект").isEmpty)
        #expect(try store.search(query: "   ").isEmpty)
        #expect(try store.search(query: "неттакихслов").isEmpty)
        #expect(throws: MemoryFailure.self) {
            _ = try store.read(identifier: "../main/notes/other.md")
        }
        let page = try store.read(identifier: "notes/tracker.md")
        #expect(page.title == "Трекер")
        #expect(page.text.contains("Слова про трекер находятся здесь."))
    }

    @Test func searchStopsAtTwenty() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let notes = fixture.personal.appendingPathComponent("many", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: true)
        for index in 1 ... 21 {
            let name = String(format: "note-%02d.md", index)
            try Data("# Метка \(index)\n\nобщееслово\n".utf8).write(to: notes.appendingPathComponent(name))
        }
        let hits = try FolderMemoryStore(root: fixture.personal).search(query: "общееслово")
        #expect(hits.count == 20)
    }

    @Test func rememberAddsAFileAndLeavesThePreviousOnes() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let store = FolderMemoryStore(root: fixture.personal)
        let kept = try Data(contentsOf: fixture.personal.appendingPathComponent("notes/tracker.md"))
        let mainNote = try Data(contentsOf: fixture.main.appendingPathComponent("notes/other.md"))
        let first = try store.remember(MemoryDraft(title: "Первая", slug: "T-203", body: "Текст первой"))
        let second = try store.remember(MemoryDraft(title: "Вторая", slug: "T-203", body: "Текст второй"))
        #expect(first != second)
        #expect(FileManager.default.fileExists(atPath: fixture.personal.appendingPathComponent(first).path))
        let firstText = try String(contentsOf: fixture.personal.appendingPathComponent(first), encoding: .utf8)
        let secondText = try String(contentsOf: fixture.personal.appendingPathComponent(second), encoding: .utf8)
        #expect(firstText.contains("title: \"Первая\""))
        #expect(firstText.contains("Текст первой"))
        #expect(secondText.contains("Текст второй"))
        #expect(try Data(contentsOf: fixture.personal.appendingPathComponent("notes/tracker.md")) == kept)
        #expect(try Data(contentsOf: fixture.main.appendingPathComponent("notes/other.md")) == mainNote)
        let found = try store.search(query: "Первая")
        #expect(found.map(\.title) == ["Первая"])
    }

    @Test func openingDoesNotCreateADeskFolder() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let desk = try TestDesk()
        defer { desk.remove() }
        let memory = FolderMemoryStore(root: fixture.personal)
        _ = DeskModel.opening(store: desk.store, memory: memory)
        #expect(!FileManager.default.fileExists(atPath: fixture.personal.appendingPathComponent("desk").path))
    }

    @Test func resolveUsesPersonalOrTheArgument() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let config = fixture.root.appendingPathComponent("config.json")
        let json = """
        {"projects":{"main":{"path":"\(fixture.main.path)"},"personal":{"path":"\(fixture.personal.path)"}}}
        """
        try Data(json.utf8).write(to: config)
        let resolved = PersonalMemory.resolve(arguments: [], config: config)
        #expect(resolved?.standardizedFileURL.path == fixture.personal.standardizedFileURL.path)
        let forced = fixture.root.appendingPathComponent("forced", isDirectory: true)
        let chosen = PersonalMemory.resolve(arguments: ["--memory", forced.path], config: config)
        #expect(chosen?.standardizedFileURL.path == forced.standardizedFileURL.path)
        let missing = fixture.root.appendingPathComponent("no-config.json")
        #expect(PersonalMemory.resolve(arguments: [], config: missing) == nil)
        let direct = fixture.root.appendingPathComponent("memory.json")
        let directJSON = "{\"memoryPath\":\"\(fixture.personal.path)\"}"
        try Data(directJSON.utf8).write(to: direct)
        let directResolved = PersonalMemory.resolve(arguments: [], config: direct)
        #expect(directResolved?.standardizedFileURL.path == fixture.personal.standardizedFileURL.path)
    }

    @Test func defaultConfigLivesInApplicationSupportDesk() {
        let home = URL(fileURLWithPath: "/Users/tester", isDirectory: true)
        let url = PersonalMemory.defaultConfigURL(home: home)
        #expect(url.standardizedFileURL.path == "/Users/tester/Library/Application Support/Avedo/memory.json")
    }

    @Test func repeatedSearchDoesNotRereadUnchangedFiles() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let probe = ReadProbe()
        let store = FolderMemoryStore(root: fixture.personal) { url in
            probe.record(isMainThread: Thread.isMainThread)
            return try? Data(contentsOf: url)
        }
        let first = try store.search(query: "трекер")
        #expect(first.map(\.title) == ["Трекер"])
        #expect(probe.reads == 1)
        _ = try store.search(query: "TRACKER")
        _ = try store.search(query: "неттакихслов")
        #expect(probe.reads == 1)

        let extra = fixture.personal.appendingPathComponent("notes/second.md")
        try Data("# Вторая\n\nновоеслово\n".utf8).write(to: extra)
        let added = try store.search(query: "новоеслово")
        #expect(added.map(\.title) == ["Вторая"])
        #expect(probe.reads == 2)

        let tracker = fixture.personal.appendingPathComponent("notes/tracker.md")
        try Data("---\ntitle: \"Трекер\"\n---\n\nТеперь тут другоеслово.\n".utf8).write(to: tracker)
        let changed = try store.search(query: "другоеслово")
        #expect(changed.map(\.title) == ["Трекер"])
        #expect(probe.reads == 3)
    }

    @Test func searchAsyncRunsOffMainThreadAndKeepsHits() async throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let probe = ReadProbe()
        let store = FolderMemoryStore(root: fixture.personal) { url in
            probe.record(isMainThread: Thread.isMainThread)
            return try? Data(contentsOf: url)
        }
        let hits = try await store.searchAsync(query: "трекер", embedding: EmbeddingChoice())
        #expect(hits.map(\.title) == ["Трекер"])
        #expect(probe.reads == 1)
        #expect(probe.sawMainThread == false)
    }

    @Test func rememberDoesNotRewriteSettings() throws {
        let fixture = try MemoryFixture()
        defer { fixture.remove() }
        let desk = try TestDesk()
        defer { desk.remove() }
        var snapshot = DeskSnapshot.sample()
        snapshot.settings.commands = [
            AgentCommand(
                id: "probe",
                title: "probe",
                executable: "/opt/tools/probe",
                arguments: ["--quiet", "--answer"],
                oneShotFlags: ["--answer"]
            ),
        ]
        snapshot.settings.place.cardID = "PRJ-109"
        snapshot.settings.place.section = .today
        try desk.store.save(snapshot)
        let settingsURL = desk.folder.appendingPathComponent("settings.json")
        let before = try Data(contentsOf: settingsURL)
        let model = DeskModel.opening(
            store: desk.store,
            memory: FolderMemoryStore(root: fixture.personal)
        )
        model.remember()
        let after = try Data(contentsOf: settingsURL)
        #expect(after == before)
        let loaded = try FileDeskStore(directory: desk.folder).load()
        #expect(loaded.settings.commands == snapshot.settings.commands)
        #expect(loaded.settings.place == snapshot.settings.place)
        #expect(model.costLine.value == Money.notCalculated)
    }
}

private struct MemoryFixture {
    let root: URL
    let personal: URL
    let main: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-memory-\(UUID().uuidString)", isDirectory: true)
        personal = root.appendingPathComponent("personal", isDirectory: true)
        main = root.appendingPathComponent("main", isDirectory: true)
        try FileManager.default.createDirectory(at: personal.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: personal.appendingPathComponent(".secret"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: main.appendingPathComponent("notes"), withIntermediateDirectories: true)
        try Data("""
        ---
        title: "Трекер"
        type: note
        ---

        Слова про трекер находятся здесь.
        """.utf8).write(to: personal.appendingPathComponent("notes/tracker.md"))
        try Data("# Тайное\n\nтайноеслово\n".utf8).write(to: personal.appendingPathComponent(".secret/hidden.md"))
        try Data("# Чужой\n\nчужой проект про трекер\n".utf8).write(to: main.appendingPathComponent("notes/other.md"))
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

private final class ReadProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var main = false

    func record(isMainThread: Bool) {
        lock.lock()
        count += 1
        if isMainThread { main = true }
        lock.unlock()
    }

    var reads: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    var sawMainThread: Bool {
        lock.lock()
        defer { lock.unlock() }
        return main
    }
}

private struct TestDesk {
    let folder: URL
    let store: FileDeskStore

    init() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-memory-data-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = FileDeskStore(directory: folder)
        try store.save(.sample())
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    private var root: URL { folder }
}
