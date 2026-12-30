import Foundation
import Testing
@testable import AvedoCore

private final class TestEmbeddingCalculator: EmbeddingCalculating, @unchecked Sendable {
    typealias Handler = ([String], EmbeddingPurpose) throws -> [[Double]]

    private let lock = NSLock()
    private var _calls: [[String]] = []
    private var _purposes: [EmbeddingPurpose] = []
    private var _handler: Handler

    init(handler: @escaping Handler = TestEmbeddingCalculator.defaultHandler) {
        _handler = handler
    }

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

    var handler: Handler {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _handler
        }
        set {
            lock.lock()
            _handler = newValue
            lock.unlock()
        }
    }

    static func defaultHandler(texts: [String], purpose: EmbeddingPurpose) -> [[Double]] {
        texts.map { text in
            let lower = text.lowercased()
            var vector = [Double](repeating: 0, count: 3)
            if lower.contains("договор") { vector[0] = 1 }
            if lower.contains("письмо") { vector[1] = 1 }
            if lower.contains("сервер") { vector[2] = 1 }
            if vector.allSatisfy({ $0 == 0 }) { vector[0] = 0.5; vector[2] = 0.5 }
            return vector
        }
    }

    func embed(texts: [String], choice: EmbeddingChoice, purpose: EmbeddingPurpose) async throws -> [[Double]] {
        lock.lock()
        _calls.append(texts)
        _purposes.append(purpose)
        let handler = _handler
        lock.unlock()
        return try handler(texts, purpose)
    }
}

@MainActor
struct EmbeddingIndexingModelTests {
    private func note(_ id: String, title: String = "Заметка", body: String = "Текст") -> NotesIndexEntry {
        NotesIndexEntry(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: "Работа",
            title: title,
            created: 1,
            modified: 2,
            body: body
        )
    }

    private func makeModel(
        cards: [WorkCard] = [],
        notes: [String: NotesIndexEntry] = [:],
        mails: [String: MailIndexEntry] = [:]
    ) throws -> (model: AvedoModel, folder: URL) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-embeddings-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = cards
        let model = AvedoModel(snapshot: snapshot, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        model.notesIndexEntries = notes
        model.mailIndexEntries = mails
        return (model, folder)
    }

    @Test func buildReportsMissingSettingsCalculatorAndDocuments() async throws {
        let (model, folder) = try makeModel()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.embeddingBaseURL = ""
        model.embeddingName = ""
        #expect(!model.semanticSearchIsConfigured)
        #expect(model.semanticSearchNotice == deskLocalized("Смысловой поиск не настроен."))
        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexNotice == deskLocalized("Укажите адрес сервиса и имя модели в настройках."))
        #expect(!model.embeddingIndexRunning)

        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        #expect(model.semanticSearchIsConfigured)
        #expect(model.semanticSearchNotice == deskLocalized("Индекс не построен."))
        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexNotice == deskLocalized("Сервис эмбеддингов не подключён."))

        model.use(TestEmbeddingCalculator())
        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexNotice == deskLocalized("Нет данных для индексации."))
        #expect(!model.semanticSearchIsReady)
    }

    @Test func buildReportsVectorCountEmptyDimensionAndServiceFailures() async throws {
        let (wrongCount, folder1) = try makeModel(notes: ["n1": note("n1", body: "Договор")])
        defer { try? FileManager.default.removeItem(at: folder1) }
        wrongCount.use(TestEmbeddingCalculator { _, _ in [] })
        await wrongCount.buildEmbeddingIndex()
        #expect(wrongCount.embeddingIndexNotice?.contains("неверное число векторов") == true)
        #expect(!wrongCount.embeddingIndexReady)
        #expect(!wrongCount.embeddingIndexRunning)

        let (empty, folder2) = try makeModel(notes: ["n1": note("n1", body: "Договор")])
        defer { try? FileManager.default.removeItem(at: folder2) }
        empty.use(TestEmbeddingCalculator { texts, _ in texts.map { _ in [0, 0] } })
        await empty.buildEmbeddingIndex()
        #expect(empty.embeddingIndexNotice?.contains("пустой вектор") == true)
        #expect(!empty.embeddingIndexReady)

        let (mismatch, folder3) = try makeModel(notes: [
            "n1": note("n1", body: "Первый"),
            "n2": note("n2", body: "Второй"),
        ])
        defer { try? FileManager.default.removeItem(at: folder3) }
        mismatch.use(TestEmbeddingCalculator { texts, _ in
            texts.enumerated().map { index, _ in [Double](repeating: 1, count: index == 0 ? 2 : 3) }
        })
        await mismatch.buildEmbeddingIndex()
        #expect(mismatch.embeddingIndexNotice?.contains("Размерность вектора изменилась: 2 → 3") == true)
        #expect(!mismatch.embeddingIndexReady)

        let (failed, folder4) = try makeModel(notes: ["n1": note("n1", body: "Договор")])
        defer { try? FileManager.default.removeItem(at: folder4) }
        failed.use(TestEmbeddingCalculator { _, _ in
            throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "offline"])
        })
        await failed.buildEmbeddingIndex()
        #expect(failed.embeddingIndexNotice?.contains("Не удалось построить индекс") == true)
        #expect(failed.embeddingIndexNotice?.contains("offline") == true)
        #expect(!failed.embeddingIndexReady)
    }

    @Test func buildBatchesLargeNoteSetAndLoadsCorruptIndexAsEmpty() async throws {
        var notes: [String: NotesIndexEntry] = [:]
        for index in 0 ..< 17 {
            notes["n\(index)"] = note("n\(index)", title: "Заметка \(index)", body: "Текст \(index)")
        }
        let (model, folder) = try makeModel(notes: notes)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = TestEmbeddingCalculator()
        model.use(fake)

        await model.buildEmbeddingIndex()
        #expect(fake.calls.map(\.count) == [16, 1])
        #expect(model.embeddingIndexCount == 17)
        #expect(model.embeddingIndexTotal == 17)
        #expect(model.embeddingIndexDone == 17)
        #expect(model.embeddingIndexReady)
        #expect(model.embeddingIndexIsCurrent)
        #expect(model.embeddingIndexBuiltAt != nil)

        let file = folder.appendingPathComponent("embeddings-index.json")
        #expect(FileManager.default.fileExists(atPath: file.path))
        try Data("{broken".utf8).write(to: file)

        let reopened = AvedoModel(snapshot: .empty, store: nil)
        reopened.embeddingProvider = .ollama
        reopened.embeddingBaseURL = "http://127.0.0.1:11434"
        reopened.embeddingName = "bge-m3"
        reopened.embeddingIndexFileURL = file
        reopened.loadEmbeddingIndexIfNeeded()
        #expect(!reopened.embeddingIndexReady)
        #expect(reopened.embeddingIndexCount == 0)
        #expect(reopened.embeddingIndexBuiltAt == nil)
        #expect(!reopened.embeddingIndexIsCurrent)
        #expect(!reopened.semanticSearchIsReady)
    }

    @Test func semanticSearchCachesSuccessfulQueriesAndDoesNotCacheErrors() async throws {
        let (model, folder) = try makeModel(
            notes: [
                "n1": note("n1", title: "Смета", body: "Договор с подрядчиком"),
                "n2": note("n2", title: "Сервер", body: "Настроить сервер"),
            ]
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = TestEmbeddingCalculator()
        model.use(fake)
        await model.buildEmbeddingIndex()
        #expect(model.embeddingIndexReady)

        let callsAfterBuild = fake.calls.count
        let hits = await model.semanticSearch(query: "договор")
        #expect(hits.contains { $0.kind == .note && $0.sourceID == "n1" })
        let callsAfterFirst = fake.calls.count
        #expect(callsAfterFirst == callsAfterBuild + 1)
        let cached = await model.semanticSearch(query: "  договор  ")
        #expect(cached == hits)
        #expect(fake.calls.count == callsAfterFirst)
        #expect(fake.purposes.last == .query)

        #expect(await model.semanticSearch(query: "   ").isEmpty)
        #expect(fake.calls.count == callsAfterFirst)

        fake.handler = { _, _ in
            throw NSError(domain: "test", code: 2, userInfo: [NSLocalizedDescriptionKey: "offline"])
        }
        let failed = await model.semanticSearch(query: "сервер")
        #expect(failed.isEmpty)
        #expect(model.semanticNotice?.contains("Смысловой поиск недоступен") == true)
        #expect(model.semanticNotice?.contains("offline") == true)

        fake.handler = TestEmbeddingCalculator.defaultHandler
        let recovered = await model.semanticSearch(query: "сервер")
        #expect(recovered.contains { $0.sourceID == "n2" })
        #expect(model.semanticNotice == nil)
    }

    @Test func semanticHitsResolveTitlesExcerptsAndOpenTaskAndNote() async throws {
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(
                id: "T-1",
                title: "Договор с подрядчиком",
                column: .new,
                quadrant: 1,
                who: "Иван",
                description: ""
            ),
        ]
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-embeddings-hits-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let model = AvedoModel(snapshot: snapshot, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = folder.appendingPathComponent("embeddings-index.json")
        model.notesIndexEntries = [
            "n1": note("n1", title: "", body: "Договор без названия"),
        ]
        model.mailIndexEntries = [
            "m1": MailIndexEntry(
                subject: "",
                sender: "",
                received: 100,
                mailboxID: "box-1",
                messageID: "1",
                body: "Договор подписан"
            ),
        ]
        let fake = TestEmbeddingCalculator()
        model.use(fake)
        await model.buildEmbeddingIndex()

        let hits = await model.semanticSearch(query: "договор", limit: 10)
        let taskHit = try #require(hits.first { $0.kind == .task && $0.sourceID == "T-1" })
        #expect(taskHit.excerpt == "Иван")
        let noteHit = try #require(hits.first { $0.kind == .note && $0.sourceID == "n1" })
        #expect(noteHit.title == deskLocalized("Без названия"))
        #expect(noteHit.excerpt == "Договор без названия")
        let mailHit = try #require(hits.first { $0.kind == .mail && $0.sourceID == "m1" })
        #expect(mailHit.title == deskLocalized("Без темы"))

        let mail = await model.hybridSearchMail(query: "договор", scope: .all)
        #expect(mail.map(\.id) == ["m1"])
        let linkedOnly = await model.hybridSearchMail(query: "договор", scope: .all, linkedOnly: true)
        #expect(linkedOnly.isEmpty)

        model.requestSemanticMailSearch(query: "договор", scope: .all, linkedOnly: false)
        let mailRequestFinished = await waitUntil {
            model.semanticMailIDs == ["m1"] && !model.semanticMailQueryKey.isEmpty
        }
        #expect(mailRequestFinished)
        model.requestSemanticMailSearch(query: "   ", scope: .all, linkedOnly: false)
        #expect(model.semanticMailIDs.isEmpty)
        #expect(model.semanticMailQueryKey.isEmpty)

        model.openSemanticHit(taskHit)
        #expect(model.place.cardID == "T-1")
        #expect(model.taskWindowID == "T-1")
        model.openSemanticHit(noteHit)
        #expect(model.place.section == .notes)
        #expect(model.notesSelectedID == "n1")
    }
}
