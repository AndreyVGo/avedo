import Foundation
import Testing
@testable import DeskCore

@MainActor
struct MemoryModelTests {
    @Test func openingDoesNotReadOrWriteMemory() throws {
        let memory = RecordingMemory()
        let model = DeskModel.opening(store: TestDeskStore(.empty), memory: memory)
        #expect(memory.searches == 0)
        #expect(memory.reads == 0)
        #expect(memory.writes.isEmpty)
        #expect(model.memoryHits.isEmpty)
        #expect(model.memoryText == nil)
    }

    @Test func emptyQueryDoesNotSearch() {
        let memory = RecordingMemory()
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(memory)
        model.query = "   "
        #expect(memory.searches == 0)
        #expect(model.memoryHits.isEmpty)
        #expect(model.memoryStatus == nil)
    }

    @Test func searchPublishesHitsAndOpeningANoteKeepsTheCard() async throws {
        let memory = RecordingMemory()
        memory.hits = [MemoryHit(id: "notes/tracker.md", title: "Трекер", excerpt: "запрет")]
        memory.page = MemoryText(id: "notes/tracker.md", title: "Трекер", text: "Агенту нельзя писать в трекер.")
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(memory)
        let card = model.place.cardID
        model.query = "трекер"
        await waitUntil { memory.searches == 1 && !model.memoryHits.isEmpty }
        #expect(memory.searches == 1)
        #expect(model.memoryHits.map(\.title) == ["Трекер"])
        model.openMemory("notes/tracker.md")
        #expect(memory.reads == 1)
        #expect(memory.writes.isEmpty)
        #expect(model.memoryText?.text == "Агенту нельзя писать в трекер.")
        #expect(model.place.cardID == card)
    }

    @Test func rememberWritesThePlaceNoteAndNotTheSession() async throws {
        let probe = try AgentProbe()
        let memory = RecordingMemory()
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "P-1", title: "Вернувшаяся карточка", column: .back, quadrant: 1, who: "Иван"),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "P-1")
        snapshot.settings.commands = [probe.command()]
        let model = DeskModel(snapshot: snapshot, store: nil, memory: memory)
        defer {
            model.stopAgent()
            probe.remove()
        }
        model.show(section: .tasks)
        #expect(model.memoryDraft()?.title == "Вернувшаяся карточка")
        #expect(memory.writes.isEmpty)

        model.askAgent()
        model.beginAgent(probe.commandID)
        let inbox = try await probe.waitInbox()
        #expect(memory.writes.isEmpty)
        #expect(memory.searches == 0)
        #expect(model.agentSession?.isRunning == true)
        model.remember()
        model.remember()
        #expect(memory.writes.count == 2)
        #expect(memory.writes[0].title == "Вернувшаяся карточка")
        #expect(memory.writes[0].body.contains("Место: task"))
        #expect(memory.writes[0].body.contains("На экране:"))
        #expect(!memory.writes[0].body.contains(inbox))
        #expect(!memory.writes[0].body.contains("\"place\""))
        #expect(memory.writes[0] == memory.writes[1])
        #expect(model.memoryStatus == MemoryCopy.saved)
        #expect(model.cards == snapshot.cards)
        #expect(model.costLine.value == Money.notCalculated)
    }

    @Test func emptyAnalyticsRemembersThatItIsNotCalculated() throws {
        let memory = RecordingMemory()
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(memory)
        model.show(section: .analytics)
        model.remember()
        let draft = try #require(memory.writes.first)
        #expect(draft.title == "Аналитика")
        #expect(draft.body.contains("не рассчитано"))
        #expect(!draft.body.contains("₽"))
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func filledAnalyticsDoesNotCopyTheNumbers() {
        let memory = RecordingMemory()
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(memory)
        model.hoursDraft = "48"
        model.clientDraft = "7500"
        model.internalDraft = "3000"
        model.applyMoney()
        model.show(section: .analytics)
        model.remember()
        let body = memory.writes.first?.body ?? ""
        #expect(!body.contains("48"))
        #expect(!body.contains("7500"))
        #expect(!body.contains("3000"))
        #expect(body.contains("вписаны"))
    }

    @Test func aTreeNodeAndAnEmptyPlaceDoNotWrite() {
        let memory = RecordingMemory()
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(memory)
        model.place = Place(section: .tasks, taskLayout: .tree, cardID: "desk")
        model.remember()
        #expect(memory.writes.isEmpty)
        #expect(model.memoryStatus == MemoryCopy.nothing)

        model.place = Place(section: .tasks, taskLayout: .board, cardID: nil)
        model.remember()
        #expect(memory.writes.isEmpty)
        #expect(model.memoryStatus == MemoryCopy.nothing)
    }

    @Test func searchReadsTheSameEmbeddingAndDoesNotCallIt() async throws {
        let memory = RecordingMemory()
        memory.hits = [MemoryHit(id: "desk/consent.md", title: "Уведомлений в заметке", excerpt: "текст")]
        let store = TestDeskStore(fixtureSnapshot())
        let model = DeskModel(snapshot: fixtureSnapshot(), store: store, memory: memory)
        let savesBefore = store.saves
        model.embeddingProvider = .ollama
        model.embeddingName = "nomic-embed-text"
        let savesAfterChoice = store.saves
        model.query = "Уведомлений"
        await waitUntil { model.memoryHits.map(\.title) == ["Уведомлений в заметке"] }
        #expect(model.boardCards(in: .back).contains { $0.id == "T-203" })
        #expect(model.memoryHits.map(\.title) == ["Уведомлений в заметке"])
        #expect(memory.seenEmbeddings.last == EmbeddingChoice(provider: .ollama, name: "nomic-embed-text"))
        #expect(model.taskSearchEmbedding == EmbeddingChoice(provider: .ollama, name: "nomic-embed-text"))
        #expect(store.saves == savesAfterChoice)
        #expect(store.snapshot.settings.embedding.provider == .ollama)

        model.openMemory("desk/consent.md")
        #expect(model.embeddingProvider == .ollama)
        #expect(model.embeddingName == "nomic-embed-text")
        #expect(store.saves == savesAfterChoice)

        model.embeddingName = ""
        model.embeddingProvider = .api
        model.query = "Уведомление"
        await waitUntil { memory.searches == 2 }
        model.query = "Уведомлений"
        await waitUntil { memory.searches == 3 && memory.seenEmbeddings.last == EmbeddingChoice() }
        #expect(model.memoryHits.map(\.title) == ["Уведомлений в заметке"])
        #expect(memory.seenEmbeddings.last == EmbeddingChoice())
        #expect(model.taskSearchEmbedding == EmbeddingChoice())

        let searches = memory.searches
        model.query = "   "
        #expect(memory.searches == searches)
        #expect(model.memoryHits.isEmpty)
        #expect(store.saves > savesBefore)
        #expect(store.snapshot.settings.embedding.isDefault)
    }

    @Test func missingMemoryDoesNotInventANote() {
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.show(section: .tasks)
        model.remember()
        #expect(model.memoryStatus == MemoryCopy.missing)
        #expect(model.memoryHits.isEmpty)
        #expect(model.memoryText == nil)
        model.query = "трекер"
        #expect(model.memoryHits.isEmpty)
        #expect(model.memoryStatus == MemoryCopy.missing)
    }

    @Test func repeatedQueryDoesNotSearchAgain() async {
        let memory = RecordingMemory()
        memory.hits = [MemoryHit(id: "notes/tracker.md", title: "Трекер", excerpt: "запрет")]
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(memory)
        model.query = "трекер"
        await waitUntil { memory.searches == 1 && !model.memoryHits.isEmpty }
        #expect(memory.searches == 1)
        #expect(model.memoryHits.map(\.title) == ["Трекер"])

        model.query = "трекер"
        #expect(memory.searches == 1)
        model.query = "  Трекер  "
        #expect(memory.searches == 1)
        #expect(model.memoryHits.map(\.title) == ["Трекер"])
        #expect(model.memoryStatus == nil)

        model.query = "трекер задач"
        await waitUntil { memory.searches == 2 }
        #expect(memory.searches == 2)
    }

    @Test func sameQueryWithAnotherEmbeddingSearchesAgain() async {
        let memory = RecordingMemory()
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(memory)
        model.query = "трекер"
        await waitUntil { memory.searches == 1 }
        #expect(memory.searches == 1)
        model.embeddingProvider = .ollama
        model.embeddingName = "nomic-embed-text"
        model.query = "трекер"
        await waitUntil { memory.searches == 2 }
        #expect(memory.searches == 2)
        #expect(memory.seenEmbeddings.last == EmbeddingChoice(provider: .ollama, name: "nomic-embed-text"))
    }

    @Test func replacingTheMemorySearchesTheSameQueryAgain() async {
        let first = RecordingMemory()
        let second = RecordingMemory()
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(first)
        model.query = "трекер"
        await waitUntil { first.searches == 1 }
        #expect(first.searches == 1)
        model.use(second)
        model.query = "трекер"
        await waitUntil { second.searches == 1 }
        #expect(first.searches == 1)
        #expect(second.searches == 1)
    }

    @Test func emptyQueryClearsHitsAndAllowsTheSameQueryAgain() async {
        let memory = RecordingMemory()
        memory.hits = [MemoryHit(id: "notes/tracker.md", title: "Трекер", excerpt: "запрет")]
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(memory)
        model.query = "трекер"
        await waitUntil { memory.searches == 1 && !model.memoryHits.isEmpty }
        #expect(memory.searches == 1)
        model.query = "   "
        #expect(model.memoryHits.isEmpty)
        #expect(memory.searches == 1)
        model.query = "трекер"
        await waitUntil { memory.searches == 2 && !model.memoryHits.isEmpty }
        #expect(memory.searches == 2)
        #expect(model.memoryHits.map(\.title) == ["Трекер"])
    }

    @Test func searchFailureShowsStatusAndClearsHits() async {
        let memory = RecordingMemory()
        memory.hits = [MemoryHit(id: "notes/tracker.md", title: "Трекер", excerpt: "запрет")]
        memory.failure = MemoryFailure("нет связи")
        let model = DeskModel(snapshot: fixtureSnapshot(), store: nil)
        model.use(memory)
        model.query = "трекер"
        await waitUntil { model.memoryStatus == "\(MemoryCopy.failed) нет связи" }
        #expect(model.memoryHits.isEmpty)
        #expect(model.memoryStatus == "\(MemoryCopy.failed) нет связи")
        model.query = "трекер"
        for _ in 0 ..< 5 { await Task.yield() }
        #expect(memory.searches == 1)
        #expect(model.memoryStatus == "\(MemoryCopy.failed) нет связи")
    }

    @Test func newQueryCancelsThePreviousMemoryTaskAndDropsAStaleReply() async {
        let memory = DelayedMemory()
        memory.delayQuery = "первый"
        memory.hitsForQuery = [
            "первый": [MemoryHit(id: "old", title: "старое", excerpt: "")],
            "второй": [MemoryHit(id: "M1", title: "Новое", excerpt: "")],
        ]
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(memory)
        model.query = "первый"
        await waitUntil { memory.delayedSearchArrived() }
        let first = model.memoryTask
        #expect(first != nil)

        model.query = "второй"
        #expect(first?.isCancelled == true)
        await waitUntil { model.memoryHits.map(\.id) == ["M1"] }
        memory.releaseDelayed()
        await waitUntil { memory.finishedQueries().contains("первый") }
        for _ in 0 ..< 5 { await Task.yield() }
        #expect(model.memoryHits.map(\.id) == ["M1"])
        #expect(model.memoryStatus == nil)
    }

    private func waitUntil(_ condition: () -> Bool) async {
        #expect(await AgentProbe.waitUntil(condition))
    }

    private func fixtureSnapshot() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-203", title: "Рассылка уведомлений", column: .back, quadrant: 1),
        ]
        snapshot.settings.place = Place(section: .tasks, taskLayout: .board, cardID: "T-203")
        return snapshot
    }
}

private final class RecordingMemory: MemoryStoring {
    var searches = 0
    var reads = 0
    var writes: [MemoryDraft] = []
    var hits: [MemoryHit] = []
    var page: MemoryText?
    var failure: Error?

    var seenEmbeddings: [EmbeddingChoice] = []

    func search(query: String, embedding: EmbeddingChoice) throws -> [MemoryHit] {
        searches += 1
        seenEmbeddings.append(embedding)
        if let failure { throw failure }
        return hits
    }

    func read(identifier: String) throws -> MemoryText {
        reads += 1
        return page ?? MemoryText(id: identifier, title: identifier, text: "")
    }

    func remember(_ draft: MemoryDraft) throws -> String {
        writes.append(draft)
        return "desk/\(draft.slug).md"
    }
}

private final class DelayedMemory: MemoryStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var queries: [String] = []
    private var finished: [String] = []
    private var continuation: CheckedContinuation<Void, Never>?
    var delayQuery: String?
    var hitsForQuery: [String: [MemoryHit]] = [:]
    var defaultHits: [MemoryHit] = []

    func recordedQueries() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return queries
    }

    func finishedQueries() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func delayedSearchArrived() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return continuation != nil
    }

    func releaseDelayed() {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume()
    }

    func search(query: String, embedding: EmbeddingChoice) throws -> [MemoryHit] {
        _ = embedding
        _ = note(query: query)
        return hits(for: query)
    }

    func read(identifier: String) throws -> MemoryText {
        throw MemoryFailure("нет")
    }

    func remember(_ draft: MemoryDraft) throws -> String {
        draft.slug
    }

    func searchAsync(query: String, embedding: EmbeddingChoice) async throws -> [MemoryHit] {
        _ = embedding
        let shouldDelay = note(query: query)
        if shouldDelay {
            await withCheckedContinuation { (pending: CheckedContinuation<Void, Never>) in
                lock.lock()
                continuation = pending
                lock.unlock()
            }
        }
        let result = hits(for: query)
        lock.lock()
        finished.append(query)
        lock.unlock()
        return result
    }

    private func note(query: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        queries.append(query)
        return delayQuery == query && queries.count == 1
    }

    private func hits(for query: String) -> [MemoryHit] {
        lock.lock()
        defer { lock.unlock() }
        return hitsForQuery[query] ?? defaultHits
    }
}
