import Foundation
import Testing
@testable import DeskCore

private final class FakeEmbeddingCalculator: EmbeddingCalculating, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    private var _purposes: [EmbeddingPurpose] = []

    var calls: [[String]] {
        lock.lock()
        defer { lock.unlock() }
        return _calls
    }

    var purposes: [EmbeddingPurpose] {
        lock.lock()
        defer { lock.unlock() }
        return _purposes
    }

    var embeddedTexts: [String] { calls.flatMap { $0 } }

    func embed(texts: [String], choice: EmbeddingChoice, purpose: EmbeddingPurpose) async throws -> [[Double]] {
        lock.lock()
        _calls.append(texts)
        _purposes.append(purpose)
        lock.unlock()
        return texts.map { text in
            let lower = text.lowercased()
            var vector = [Double](repeating: 0, count: 4)
            if lower.contains("договор") { vector[0] = 1 }
            if lower.contains("письмо") { vector[1] = 1 }
            if lower.contains("сервер") { vector[2] = 1 }
            if vector.allSatisfy({ $0 == 0 }) { vector[3] = 1 }
            return vector
        }
    }
}

@MainActor
struct EmbeddingIndexTests {
    @Test func indexSearchUsesCosineAndIgnoresOtherDimensions() {
        var index = EmbeddingIndex(
            modelKey: "ollama|http://127.0.0.1:11434|bge-m3",
            dimension: 3,
            records: [
                EmbeddingRecord(
                    kind: .note,
                    sourceID: "n1",
                    fingerprint: "a",
                    vector: EmbeddingMath.normalized([Float(1), 0, 0])
                ),
                EmbeddingRecord(
                    kind: .note,
                    sourceID: "n2",
                    fingerprint: "b",
                    vector: EmbeddingMath.normalized([Float(0), 1, 0])
                ),
                EmbeddingRecord(
                    kind: .task,
                    sourceID: "t1",
                    fingerprint: "c",
                    vector: [1, 0]
                ),
            ]
        )
        let hits = index.search(vector: [Float(1), 0, 0], limit: 5, minScore: 0.4)
        #expect(hits.map(\.sourceID) == ["n1"])
        #expect(hits.first?.score == 1)
        index.prune(keeping: ["note:n1", "note:n2"], dimension: 3)
        #expect(index.records.map(\.sourceID) == ["n1", "n2"])
    }

    @Test func buildIndexesNotesMailAndTasksIncrementallyAndSearchesSemantically() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-embeddings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Настроить сервер", column: .new, quadrant: 1, description: "Отправить договор подрядчику"),
            WorkCard(id: "T-2", title: "Проверить письмо", column: .new, quadrant: 2),
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1",
                folderID: "f1",
                account: "iCloud",
                folderName: "Работа",
                title: "Письмо клиенту",
                created: 1,
                modified: 2,
                body: "Нужно отправить договор до пятницы"
            ),
            "n2": NotesIndexEntry(
                id: "n2",
                folderID: "f1",
                account: "iCloud",
                folderName: "Работа",
                title: "Сервер",
                created: 1,
                modified: 2,
                body: "Настройка почтового сервера"
            ),
        ]
        model.mailIndexEntries = [
            "m1": MailIndexEntry(
                subject: "Договор подписан",
                sender: "Клиент <client@example.ru>",
                received: 100,
                mailboxID: "box-1",
                messageID: "100",
                body: "Присылаем подписанный договор"
            )
        ]
        let fake = FakeEmbeddingCalculator()
        model.use(fake)

        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexReady)
        #expect(model.embeddingIndexCount == 5)
        #expect(model.embeddingIndexNotice == nil)
        #expect(model.embeddingIndexRunning == false)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("embeddings-index.json").path))
        #expect(fake.embeddedTexts.contains { $0.contains("Письмо клиенту") })
        #expect(fake.embeddedTexts.contains { $0.contains("Договор подписан") })
        #expect(fake.embeddedTexts.contains { $0.contains("Настроить сервер") })
        let callsAfterBuild = fake.calls.count

        await model.buildEmbeddingIndex()
        #expect(fake.calls.count == callsAfterBuild)

        let hits = await model.semanticSearch(query: "договор")
        #expect(hits.contains { $0.kind == .note && $0.sourceID == "n1" })
        #expect(hits.contains { $0.kind == .mail && $0.sourceID == "m1" })
        #expect(fake.purposes.last == .query)
        let callsAfterQuery = fake.calls.count

        model.notesIndexEntries["n1"]?.body = "Новый текст без совпадений"
        await model.buildEmbeddingIndex()
        #expect(fake.calls.count == callsAfterQuery + 1)
        #expect(fake.embeddedTexts.last?.contains("Письмо клиенту") == true)

        let reopened = DeskModel(snapshot: snapshot, store: nil)
        reopened.embeddingProvider = .ollama
        reopened.embeddingBaseURL = "http://127.0.0.1:11434"
        reopened.embeddingName = "bge-m3"
        reopened.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        reopened.notesIndexEntries = model.notesIndexEntries
        reopened.mailIndexEntries = model.mailIndexEntries
        reopened.loadEmbeddingIndexIfNeeded()
        #expect(reopened.embeddingIndexReady)
        #expect(reopened.embeddingIndexCount == 5)
    }

    @Test func backgroundRefreshIndexesChangedNotesAfterDebounce() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-embeddings-bg-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let model = DeskModel(snapshot: .empty, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1",
                folderID: "",
                account: "",
                folderName: "",
                title: "Первая",
                created: 0,
                modified: 1,
                body: "Текст"
            )
        ]
        let fake = FakeEmbeddingCalculator()
        model.use(fake)
        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexCount == 1)

        model.embeddingBackgroundDebounce = 0.02
        model.embeddingBackgroundUpdatesEnabled = true
        model.notesIndexEntries["n2"] = NotesIndexEntry(
            id: "n2",
            folderID: "",
            account: "",
            folderName: "",
            title: "Вторая",
            created: 0,
            modified: 2,
            body: "Новый договор"
        )
        var updated = false
        for _ in 0 ..< 100 {
            if model.embeddingIndexCount == 2, fake.embeddedTexts.contains(where: { $0.contains("Новая") || $0.contains("Вторая") }) {
                updated = true
                break
            }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        #expect(updated)
        #expect(model.semanticHits.isEmpty)
    }

    @Test func semanticResultsJoinWordSearchAndTaskFilter() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-embeddings-filter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-1", title: "Обычная задача", column: .new, quadrant: 4, description: "Отправить договор")
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1",
                folderID: "",
                account: "",
                folderName: "",
                title: "Смета",
                created: 0,
                modified: 1,
                body: "Договор с подрядчиком"
            )
        ]
        model.use(FakeEmbeddingCalculator())
        await model.buildEmbeddingIndex()

        let notes = await model.hybridSearchNotes(query: "договор")
        #expect(notes.map(\.id) == ["n1"])

        model.query = "договор"
        var found = false
        for _ in 0 ..< 100 {
            if model.filteredCards.contains(where: { $0.id == "T-1" }) {
                found = true
                break
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(found)
        #expect(model.semanticHits.contains { $0.kind == .task && $0.sourceID == "T-1" })
    }
}
