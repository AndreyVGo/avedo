import Foundation
import Testing
@testable import DeskCore

private final class SearchEmbeddingStub: EmbeddingCalculating, @unchecked Sendable {
    private let lock = NSLock()
    private var _queries: [String] = []
    var vectors: [String: [Double]] = [:]
    var delay: Duration = .zero

    var queries: [String] {
        lock.lock()
        defer { lock.unlock() }
        return _queries
    }

    func embed(texts: [String], choice: EmbeddingChoice, purpose: EmbeddingPurpose) async throws -> [[Double]] {
        if delay > .zero {
            try await Task.sleep(for: delay)
        }
        lock.lock()
        _queries.append(contentsOf: texts)
        lock.unlock()
        return texts.map { vectors[$0.lowercased()] ?? [0, 1] }
    }
}

@MainActor
struct GlobalSearchTests {
    private func makeModel(cards: [WorkCard]? = nil) -> DeskModel {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards ?? [
            WorkCard(id: "T-1", title: "Договор с подрядчиком", column: .new, quadrant: 1, description: "Подписать договор"),
            WorkCard(id: "T-2", title: "Закрытая задача", column: .done, quadrant: 2, description: "Договор закрыт"),
            WorkCard(id: "T-3", title: "Без совпадений", column: .new, quadrant: 1),
            WorkCard(
                id: "T-4",
                title: "Задача с веткой",
                column: .new,
                quadrant: 1,
                branches: [TaskBranch(kind: .custom, name: "Договор")]
            ),
            WorkCard(
                id: "T-5",
                title: "Задача с полем",
                column: .new,
                quadrant: 1,
                customFields: ["field": "договор"]
            ),
        ]
        snapshot.decisions = [
            Decision(id: "D-1", group: .manage, kind: "Выбрать", title: "Договор или приложение", options: ["Договор", "Приложение"])
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.notesIndexFileURL = testTempURL(prefix: "global-search-notes", filename: "notes-index.json")
        model.notesFoldersFileURL = testTempURL(prefix: "global-search-folders", filename: "notes-folders.json")
        model.mailIndexFileURL = testTempURL(prefix: "global-search-mail", filename: "mail-index.json")
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "", account: "", folderName: "Работа",
                title: "Договор", created: 1, modified: 2,
                body: "Текст про договор"
            ),
            "n2": NotesIndexEntry(
                id: "n2", folderID: "", account: "", folderName: "Работа",
                title: "Другая заметка", created: 1, modified: 1,
                body: "Без совпадений"
            ),
        ]
        model.mailIndexEntries = [
            "m1": MailIndexEntry(
                subject: "Договор во вложении",
                sender: "a@b.c",
                received: 2,
                mailboxID: "box",
                messageID: "1",
                body: "Отправляю договор"
            ),
        ]
        return model
    }

    private func session(_ model: DeskModel) -> GlobalSearchSession {
        GlobalSearchSession(model: model, debounce: .milliseconds(10))
    }

    @Test func lexicalGroupsFindTasksNotesAndMailInFixedOrder() async {
        let model = makeModel()
        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()

        #expect(session.groups.map(\.kind) == [.task, .note, .mail, .decision])
        let tasks = session.groups.first { $0.kind == .task }?.hits ?? []
        #expect(tasks.contains { $0.sourceID == "T-1" })
        #expect(tasks.contains { $0.sourceID == "T-2" })
        #expect(tasks.contains { $0.sourceID == "T-4" })
        #expect(tasks.contains { $0.sourceID == "T-5" })
        #expect(!tasks.contains { $0.sourceID == "T-3" })
        #expect(session.groups.first { $0.kind == .note }?.hits.first?.sourceID == "n1")
        #expect(session.groups.first { $0.kind == .mail }?.hits.first?.sourceID == "m1")
        #expect(session.groups.first { $0.kind == .decision }?.hits.first?.sourceID == "D-1")
        #expect(session.selection == 0)
        #expect(session.selectedHit?.sourceID == "T-1")
        #expect(session.notice == deskLocalized("Смысловой поиск не настроен."))
    }

    @Test func emptyQueryClearsResults() async {
        let model = makeModel()
        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()
        #expect(!session.groups.isEmpty)

        session.query = "   "
        await session.waitForSearch()
        #expect(session.groups.isEmpty)
        #expect(session.hits.isEmpty)
        #expect(session.phase == .idle)
        #expect(session.selection == -1)
        #expect(session.notice == nil)
    }

    @Test func groupLimitKeepsFirstEightHits() async {
        let cards = (1 ... 12).map { index in
            WorkCard(id: "T-\(index)", title: "Договор \(index)", column: .new, quadrant: 1)
        }
        let model = makeModel(cards: cards)
        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()
        let tasks = session.groups.first { $0.kind == .task }?.hits ?? []
        #expect(tasks.count == GlobalSearchSession.groupLimit)
    }

    @Test func missingIndexShowsCalmNoticeAndKeepsLexicalHits() async {
        let model = makeModel()
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = testTempURL(prefix: "global-search-index", filename: "embeddings-index.json")
        model.embeddingIndexLoaded = true
        model.embeddingIndex = nil
        let stub = SearchEmbeddingStub()
        model.use(stub)

        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()
        #expect(session.notice == deskLocalized("Индекс не построен."))
        #expect(!session.groups.isEmpty)
        #expect(stub.queries.isEmpty)
    }

    @Test func semanticHitsAreAddedWithoutDuplicates() async {
        let model = makeModel(cards: [
            WorkCard(id: "T-1", title: "Договор с подрядчиком", column: .new, quadrant: 1),
            WorkCard(id: "T-9", title: "Смысловая задача", column: .new, quadrant: 1),
        ])
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = testTempURL(prefix: "global-search-index", filename: "embeddings-index.json")
        model.embeddingIndexLoaded = true
        let stub = SearchEmbeddingStub()
        stub.vectors = ["договор": [1, 0]]
        model.use(stub)
        let choice = model.embeddingChoice
        model.embeddingIndex = EmbeddingIndex(
            modelKey: EmbeddingIndex.modelKey(for: choice),
            dimension: 2,
            records: [
                EmbeddingRecord(kind: .task, sourceID: "T-1", fingerprint: "a", vector: [1, 0]),
                EmbeddingRecord(kind: .task, sourceID: "T-9", fingerprint: "b", vector: [1, 0]),
                EmbeddingRecord(kind: .note, sourceID: "n1", fingerprint: "c", vector: [1, 0]),
                EmbeddingRecord(kind: .mail, sourceID: "m1", fingerprint: "d", vector: [1, 0]),
            ]
        )

        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()

        #expect(session.notice == nil)
        let tasks = session.groups.first { $0.kind == .task }?.hits ?? []
        #expect(tasks.filter { $0.sourceID == "T-1" }.count == 1)
        #expect(tasks.contains { $0.sourceID == "T-9" && $0.semantic })
        let notes = session.groups.first { $0.kind == .note }?.hits ?? []
        #expect(notes.filter { $0.sourceID == "n1" }.count == 1)
        let mail = session.groups.first { $0.kind == .mail }?.hits ?? []
        #expect(mail.filter { $0.sourceID == "m1" }.count == 1)
        #expect(session.groups.map(\.kind) == [.task, .note, .mail, .decision])
    }

    @Test func staleSemanticReplyDoesNotLandInANewQuery() async {
        let model = makeModel(cards: [])
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = testTempURL(prefix: "global-search-index", filename: "embeddings-index.json")
        model.embeddingIndexLoaded = true
        let stub = SearchEmbeddingStub()
        stub.vectors = ["старый": [1, 0], "новый": [0, 1]]
        stub.delay = .milliseconds(200)
        model.use(stub)
        let choice = model.embeddingChoice
        model.embeddingIndex = EmbeddingIndex(
            modelKey: EmbeddingIndex.modelKey(for: choice),
            dimension: 2,
            records: [
                EmbeddingRecord(kind: .note, sourceID: "n1", fingerprint: "a", vector: [1, 0]),
            ]
        )

        let session = session(model)
        session.query = "старый"
        _ = await waitUntil { session.phase == .loaded }
        session.query = "новый"
        await session.waitForSearch()

        #expect(session.hits.allSatisfy { $0.sourceID != "n1" })
        #expect(session.groups.isEmpty)
    }

    @Test func lowSemanticScoresAreCutFromPanel() async {
        let model = makeModel(cards: [
            WorkCard(id: "T-1", title: "Один", column: .new, quadrant: 1),
            WorkCard(id: "T-2", title: "Два", column: .new, quadrant: 1),
            WorkCard(id: "T-3", title: "Три", column: .new, quadrant: 1),
        ])
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = testTempURL(prefix: "global-search-index", filename: "embeddings-index.json")
        model.embeddingIndexLoaded = true
        let stub = SearchEmbeddingStub()
        stub.vectors = ["запрос": [1, 0]]
        model.use(stub)
        let choice = model.embeddingChoice
        model.embeddingIndex = EmbeddingIndex(
            modelKey: EmbeddingIndex.modelKey(for: choice),
            dimension: 2,
            records: [
                EmbeddingRecord(kind: .task, sourceID: "T-1", fingerprint: "a", vector: [0.80, 0.60]),
                EmbeddingRecord(kind: .task, sourceID: "T-2", fingerprint: "b", vector: [0.75, 0.6614378]),
                EmbeddingRecord(kind: .task, sourceID: "T-3", fingerprint: "c", vector: [0.50, 0.8660254]),
            ]
        )

        let session = session(model)
        session.query = "запрос"
        await session.waitForSearch()

        let tasks = session.groups.first { $0.kind == .task }?.hits ?? []
        #expect(tasks.allSatisfy { $0.semantic })
        #expect(tasks.map(\.sourceID) == ["T-1", "T-2"])
        #expect(!tasks.contains { $0.sourceID == "T-3" })
        #expect(session.notice == nil)
    }

    @Test func shortQueryDoesNotAskSemantic() async {
        let model = makeModel(cards: [
            WorkCard(id: "T-1", title: "Один", column: .new, quadrant: 1),
        ])
        model.embeddingProvider = .ollama
        model.embeddingBaseURL = "http://127.0.0.1:11434"
        model.embeddingName = "bge-m3"
        model.embeddingIndexFileURL = testTempURL(prefix: "global-search-index", filename: "embeddings-index.json")
        model.embeddingIndexLoaded = true
        let stub = SearchEmbeddingStub()
        stub.vectors = ["да": [1, 0]]
        model.use(stub)
        let choice = model.embeddingChoice
        model.embeddingIndex = EmbeddingIndex(
            modelKey: EmbeddingIndex.modelKey(for: choice),
            dimension: 2,
            records: [
                EmbeddingRecord(kind: .task, sourceID: "T-1", fingerprint: "a", vector: [1, 0]),
            ]
        )

        let session = session(model)
        session.query = "да"
        await session.waitForSearch()

        #expect(stub.queries.isEmpty)
        #expect(session.notice == nil)
        #expect(session.groups.allSatisfy { $0.hits.allSatisfy { !$0.semantic } })
    }

    @Test func openingHitKeepsQueryAndChannelText() async {
        let model = makeModel()
        let channelText = ChannelText(id: "channel-1", title: "Чат", text: "Текст чата")
        model.channelText = channelText
        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()
        #expect(model.query == "")
        #expect(model.channelText == channelText)
        #expect(model.filteredCards.count == model.cards.count)
        guard let hit = session.groups.first(where: { $0.kind == .task })?.hits.first else {
            Issue.record("нет задачи в выдаче")
            return
        }

        session.open(hit)

        #expect(model.query == "")
        #expect(model.channelText == channelText)
        #expect(model.place.section == .tasks)
    }

    @Test func openingNoteSwitchesSectionWithoutTouchingQuery() async {
        let model = makeModel()
        let session = session(model)
        session.query = "договор"
        await session.waitForSearch()
        guard let hit = session.groups.first(where: { $0.kind == .note })?.hits.first else {
            Issue.record("нет заметки в выдаче")
            return
        }

        session.open(hit)

        #expect(model.place.section == .notes)
        #expect(model.notesSelectedID == "n1")
        #expect(model.query == "")
        #expect(model.channelText == nil)
    }
}
