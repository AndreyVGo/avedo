import Foundation
import Testing
@testable import DeskCore

@MainActor
struct MailChatSearchTests {
    @Test func substituteKeepsMailAndChatAndDropsTheRest() async throws {
        let channel = FixtureChannel(rows: [
            ChannelDraft(id: "D-1", kind: "mail", date: "2026-12-01", title: "Первое письмо", excerpt: "фрагмент"),
            ChannelDraft(id: "D-2", kind: "mail", date: "2026-12-02", title: "Второе письмо", excerpt: "ещё"),
            ChannelDraft(id: "N-1", kind: "note", title: "Чужая заметка"),
            ChannelDraft(id: " ", kind: "mail", title: "Без номера"),
            ChannelDraft(id: "C-1", kind: "teams", date: "2026-12-03", title: "Чат", excerpt: "реплика"),
        ])
        let choice = EmbeddingChoice(provider: .ollama, name: "nomic-embed-text")
        let hits = try await channel.search(query: "слово", embedding: choice)
        #expect(channel.queries == ["слово"])
        #expect(channel.seen == [choice])
        #expect(hits.map(\.id) == ["D-1", "D-2", "C-1"])
        #expect(hits.map(\.kind) == [.mail, .mail, .teams])
        let page = try await channel.read(identifier: "D-1")
        #expect(page.title == "Первое письмо")
        #expect(page.text == "Текст письма")
    }

    @Test func openingAndAnEmptyQueryDoNotAskTheChannel() async throws {
        let channel = ScriptedChannel()
        let model = DeskModel.opening(store: TestDeskStore(.empty), channel: channel)
        #expect(channel.recordedQueries().isEmpty)
        #expect(model.channelHits.isEmpty)
        #expect(model.channelStatus == nil)

        channel.defaultHits = [
            ChannelHit(id: "D-1", kind: .mail, date: "", title: "Письмо", excerpt: "фрагмент"),
        ]
        model.query = "Уведомлений"
        await waitUntil { !model.channelHits.isEmpty }
        let count = channel.recordedQueries().count
        model.query = "   "
        #expect(channel.recordedQueries().count == count)
        #expect(model.channelHits.isEmpty)
        #expect(model.channelStatus == nil)
    }

    @Test func searchKeepsOrderAndDropsAStaleReply() async throws {
        let channel = ScriptedChannel()
        channel.delayQuery = "первый"
        channel.hitsForQuery = [
            "первый": [ChannelHit(id: "old", kind: .mail, date: "", title: "старое", excerpt: "")],
            "второй": [
                ChannelHit(id: "M1", kind: .mail, date: "2026-12-01", title: "Первое", excerpt: ""),
                ChannelHit(id: "M2", kind: .mail, date: "2026-12-02", title: "Второе", excerpt: ""),
                ChannelHit(id: "C1", kind: .teams, date: "2026-12-03", title: "Чат", excerpt: ""),
            ],
        ]
        let model = DeskModel(snapshot: .empty, store: nil)
        model.embeddingProvider = .ollama
        model.embeddingName = "nomic-embed-text"
        model.use(channel)
        model.query = "первый"
        await waitUntil { channel.delayedSearchArrived() }
        model.query = "второй"
        await waitUntil { model.channelHits.first?.id == "M1" }
        channel.releaseDelayedSearch()
        await waitUntil { channel.finishedQueries().contains("первый") }
        for _ in 0 ..< 5 { await Task.yield() }
        #expect(model.channelHits.map(\.id) == ["M1", "M2", "C1"])
        #expect(channel.recordedQueries() == ["первый", "второй"])
        #expect(channel.recordedChoices().allSatisfy {
            $0 == EmbeddingChoice(provider: .ollama, name: "nomic-embed-text")
        })
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func sameWordFindsTheCardTheLetterAndTheChatAndAFailureKeepsTheCard() async throws {
        let channel = ScriptedChannel()
        channel.defaultHits = numbered(mail: 11, teams: 11)
        let memory = NoteMemory()
        let model = DeskModel(snapshot: consentSnapshot(), store: nil)
        model.use(memory)
        model.use(channel)
        model.query = "Уведомлений"
        await waitUntil { model.channelHits.count == 20 && !model.memoryHits.isEmpty }
        #expect(model.boardCards(in: .back).contains { $0.id == "T-203" })
        #expect(model.memoryHits.map(\.title) == ["Уведомлений в заметке"])
        #expect(model.channelHits.prefix(10).map(\.id) == (1 ... 10).map { "M\($0)" })
        #expect(model.channelHits.suffix(10).map(\.id) == (1 ... 10).map { "C\($0)" })
        #expect(model.channelHits.prefix(10).allSatisfy { $0.kind == .mail })
        #expect(model.channelHits.suffix(10).allSatisfy { $0.kind == .teams })

        channel.fail = true
        model.query = "Уведомление"
        model.query = "Уведомлений"
        await waitUntil { model.channelStatus != nil && model.channelHits.isEmpty }
        #expect(model.boardCards(in: .back).contains { $0.id == "T-203" })
        #expect(model.memoryHits.map(\.title) == ["Уведомлений в заметке"])
        #expect(model.costLine.value == Money.notCalculated)
    }

    @Test func openingALetterKeepsThePlaceThePackageAndTheSettings() async throws {
        let marker = "МАРКЕР-ПИСЬМА-7"
        let store = TestDeskStore(AgentProbe.snapshot())
        let channel = ScriptedChannel()
        channel.defaultHits = [
            ChannelHit(id: "D-1", kind: .mail, date: "2026-12-03", title: "Письмо", excerpt: "фрагмент"),
        ]
        channel.pages = ["D-1": ChannelText(id: "D-1", title: "Письмо", text: marker)]
        let model = DeskModel.opening(store: store, channel: channel)
        model.open("T-203")
        let probe = try AgentProbe()
        defer { probe.remove() }
        let command = probe.command()
        model.commands = [command]
        let saves = store.saves
        let section = model.place.section
        let card = model.place.cardID
        let package = try #require(model.placePackage()?.json)
        model.query = "Уведомлений"
        await waitUntil { model.channelHits.contains { $0.id == "D-1" } }
        model.openChannel("D-1")
        await waitUntil { model.channelText?.text == marker }
        #expect(model.place.section == section)
        #expect(model.place.cardID == card)
        #expect(model.placePackage()?.json == package)
        #expect(store.saves == saves)
        #expect(store.snapshot.settings.commands == [command])
        model.askAgent()
        model.beginAgent(probe.commandID)
        defer { model.stopAgent() }
        let inbox = try await probe.waitInbox()
        #expect(!inbox.contains(marker))
        #expect(model.agentSession?.isRunning == true)
        #expect(store.saves == saves)
        #expect(model.costLine.value == Money.notCalculated)
    }

    @Test func repeatedQueryDoesNotAskTheChannelAgain() async throws {
        let channel = ScriptedChannel()
        channel.defaultHits = [
            ChannelHit(id: "D-1", kind: .mail, date: "", title: "Письмо", excerpt: "фрагмент"),
        ]
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(channel)
        model.query = "Уведомлений"
        await waitUntil { model.channelHits.map(\.id) == ["D-1"] }
        let first = model.channelTask
        #expect(first != nil)
        #expect(channel.recordedQueries() == ["Уведомлений"])

        model.query = "Уведомлений"
        model.query = "  уведомлений  "
        for _ in 0 ..< 5 { await Task.yield() }
        #expect(channel.recordedQueries() == ["Уведомлений"])
        #expect(first?.isCancelled == false)
        #expect(model.channelHits.map(\.id) == ["D-1"])
        #expect(model.channelStatus == nil)
    }

    @Test func newQueryCancelsThePreviousChannelTask() async throws {
        let channel = ScriptedChannel()
        channel.delayQuery = "первый"
        channel.hitsForQuery = [
            "первый": [ChannelHit(id: "old", kind: .mail, date: "", title: "старое", excerpt: "")],
            "второй": [ChannelHit(id: "M1", kind: .mail, date: "2026-12-01", title: "Новое", excerpt: "")],
        ]
        let model = DeskModel(snapshot: .empty, store: nil)
        model.use(channel)
        model.query = "первый"
        await waitUntil { channel.delayedSearchArrived() }
        let first = model.channelTask
        #expect(first != nil)

        model.query = "второй"
        #expect(first?.isCancelled == true)
        await waitUntil { model.channelHits.map(\.id) == ["M1"] }
        channel.releaseDelayedSearch()
        await waitUntil { channel.finishedQueries().contains("первый") }
        for _ in 0 ..< 5 { await Task.yield() }
        #expect(model.channelHits.map(\.id) == ["M1"])
        #expect(model.channelStatus == nil)
        #expect(channel.recordedQueries() == ["первый", "второй"])
    }
}

private func consentSnapshot() -> DeskSnapshot {
    var snapshot = DeskSnapshot.empty
    snapshot.cards = [
        WorkCard(id: "T-203", title: "Рассылка уведомлений", column: .back, quadrant: 1, who: "Иван Петров"),
    ]
    snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "T-203")
    return snapshot
}

private func numbered(mail: Int, teams: Int) -> [ChannelHit] {
    let letters = (1 ... mail).map {
        ChannelHit(id: "M\($0)", kind: .mail, date: "", title: "Письмо \($0)", excerpt: "")
    }
    let chats = (1 ... teams).map {
        ChannelHit(id: "C\($0)", kind: .teams, date: "", title: "Чат \($0)", excerpt: "")
    }
    return letters + chats
}

@MainActor
private func waitUntil(_ condition: () -> Bool) async {
    #expect(await AgentProbe.waitUntil(condition))
}

private final class FixtureChannel: ChannelStoring, @unchecked Sendable {
    let rows: [ChannelDraft]
    private let lock = NSLock()
    private var found: [String: ChannelHit] = [:]
    private(set) var queries: [String] = []
    private(set) var seen: [EmbeddingChoice] = []

    init(rows: [ChannelDraft]) {
        self.rows = rows
    }

    func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit] {
        stored(query: query, embedding: embedding)
    }

    func read(identifier: String) async throws -> ChannelText {
        guard let hit = hit(identifier) else { throw ChannelFailure("Документ не из списка поиска.") }
        return ChannelText(id: hit.id, title: hit.title, text: "Текст письма")
    }

    private func stored(query: String, embedding: EmbeddingChoice) -> [ChannelHit] {
        lock.lock()
        defer { lock.unlock() }
        queries.append(query)
        seen.append(embedding)
        let hits = rows.compactMap(ChannelHit.accepted)
        found = Dictionary(hits.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        return hits
    }

    private func hit(_ identifier: String) -> ChannelHit? {
        lock.lock()
        defer { lock.unlock() }
        return found[identifier]
    }
}

private final class ScriptedChannel: ChannelStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var queries: [String] = []
    private var seen: [EmbeddingChoice] = []
    var pages: [String: ChannelText] = [:]
    var delayQuery: String?
    var fail = false
    private var delayContinuation: CheckedContinuation<Void, Never>?
    private var finished: [String] = []
    var hitsForQuery: [String: [ChannelHit]] = [:]
    var defaultHits: [ChannelHit] = []

    func recordedQueries() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return queries
    }

    func recordedChoices() -> [EmbeddingChoice] {
        lock.lock()
        defer { lock.unlock() }
        return seen
    }

    func search(query: String, embedding: EmbeddingChoice) async throws -> [ChannelHit] {
        let shouldDelay = note(query: query, embedding: embedding)
        if fail { throw ChannelFailure("нет указателя") }
        if shouldDelay {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                lock.lock()
                delayContinuation = continuation
                lock.unlock()
            }
        }
        let result = hits(for: query)
        lock.lock()
        finished.append(query)
        lock.unlock()
        return result
    }

    func delayedSearchArrived() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return delayContinuation != nil
    }

    func releaseDelayedSearch() {
        lock.lock()
        let continuation = delayContinuation
        delayContinuation = nil
        lock.unlock()
        continuation?.resume()
    }

    func finishedQueries() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func read(identifier: String) async throws -> ChannelText {
        guard let page = page(identifier) else { throw ChannelFailure("нет") }
        return page
    }

    private func page(_ identifier: String) -> ChannelText? {
        lock.lock()
        defer { lock.unlock() }
        return pages[identifier]
    }

    private func note(query: String, embedding: EmbeddingChoice) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        queries.append(query)
        seen.append(embedding)
        return delayQuery == query && queries.count == 1
    }

    private func hits(for query: String) -> [ChannelHit] {
        lock.lock()
        defer { lock.unlock() }
        return hitsForQuery[query] ?? defaultHits
    }
}

private final class NoteMemory: MemoryStoring {
    func search(query: String, embedding: EmbeddingChoice) throws -> [MemoryHit] {
        _ = embedding
        return [MemoryHit(id: "desk/consent.md", title: "Уведомлений в заметке", excerpt: "текст")]
    }

    func read(identifier: String) throws -> MemoryText {
        throw MemoryFailure("нет")
    }

    func remember(_ draft: MemoryDraft) throws -> String { draft.slug }
}

