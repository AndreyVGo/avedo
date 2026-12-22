import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class FakeArtifactSearch: ArtifactSearching {
    struct Call: Equatable {
        var query: String
        var roots: [URL]
        var limit: Int
    }

    private(set) var calls: [Call] = []
    private(set) var cancels = 0
    private var completions: [(Result<[ArtifactSearchHit], ArtifactSearchError>) -> Void] = []

    func search(
        query: String,
        roots: [URL],
        limit: Int,
        completion: @escaping (Result<[ArtifactSearchHit], ArtifactSearchError>) -> Void
    ) {
        calls.append(Call(query: query, roots: roots, limit: limit))
        completions.append(completion)
    }

    func cancel() {
        cancels += 1
    }

    func complete(_ index: Int, with result: Result<[ArtifactSearchHit], ArtifactSearchError>) {
        guard completions.indices.contains(index) else { return }
        completions[index](result)
    }
}

@MainActor
struct ArtifactsLinksTests {
    private func tempDir(_ label: String = "artifacts-model") throws -> URL {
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

    private func makeModel(
        cards: [WorkCard] = [],
        contracts: [ContractNode] = []
    ) -> (model: DeskModel, store: TestDeskStore) {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards
        snapshot.contracts = contracts
        let store = TestDeskStore(snapshot)
        let model = DeskModel(snapshot: snapshot, store: store)
        return (model, store)
    }

    private func taskCard(
        id: String = "T-1",
        mail: [TaskMail] = [],
        letters: [TaskLetterLink] = [],
        notes: [TaskNoteLink] = []
    ) -> WorkCard {
        WorkCard(
            id: id,
            title: "Задача",
            column: .work,
            quadrant: 2,
            who: "Иван",
            comments: 3,
            description: "Описание",
            branches: [TaskBranch(kind: .customer, name: "Ромашка")],
            mail: mail,
            letters: letters,
            notes: notes
        )
    }

    // MARK: - Реестр: добавление и сохранение

    @Test func addArtifactSavesMapAndDeduplicates() throws {
        let folder = try tempDir("add-map")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Отчёт (март) № 1.txt")
        try Data("данные".utf8).write(to: file)
        let mapURL = folder.appendingPathComponent("support/artifacts-map.json")

        let (model, store) = makeModel(cards: [taskCard()])
        model.artifactsMapFileURL = mapURL
        let linkValue = model.addArtifact(url: file)
        let link = try #require(linkValue)
        #expect(link.title == "Отчёт (март) № 1.txt")
        #expect(UUID(uuidString: link.id) != nil)
        #expect(FileManager.default.fileExists(atPath: mapURL.path))
        #expect(model.artifactsNotice == nil)
        #expect(store.saves == 0)

        let loaded = ArtifactsMap.load(from: mapURL)
        #expect(loaded.entries.count == 1)
        #expect(loaded.entries[link.id]?.title == link.title)
        #expect(model.artifactsMap == loaded)
        let record = try #require(model.artifactRecord(for: link))
        #expect(record.kind == "public.plain-text")
        #expect(record.size == Int64("данные".utf8.count))

        let againValue = model.addArtifact(url: file)
        let again = try #require(againValue)
        #expect(again.id == link.id)
        #expect(model.artifactsMap.entries.count == 1)
        #expect(ArtifactsMap.load(from: mapURL).entries.count == 1)

        let missing = model.addArtifact(url: folder.appendingPathComponent("нет-файла.txt"))
        #expect(missing == nil)
        #expect(model.artifactsNotice?.contains("не найден") == true)
        #expect(model.artifactsMap.entries.count == 1)
    }

    @Test func addArtifactsReturnsUniqueLinksAndNotesPartialMisses() throws {
        let folder = try tempDir("add-many")
        defer { try? FileManager.default.removeItem(at: folder) }
        let a = folder.appendingPathComponent("a.txt")
        let b = folder.appendingPathComponent("b.txt")
        let missing = folder.appendingPathComponent("нет.txt")
        try Data("a".utf8).write(to: a)
        try Data("bb".utf8).write(to: b)

        let (model, _) = makeModel()
        model.artifactsMapFileURL = folder.appendingPathComponent("artifacts-map.json")
        let links = model.addArtifacts(urls: [a, missing, a, b])
        #expect(links.count == 2)
        #expect(Set(links.map(\.title)) == ["a.txt", "b.txt"])
        #expect(model.artifactsMap.entries.count == 2)
        #expect(model.artifactsNotice?.contains("не найдены") == true)

        let allMissing = model.addArtifacts(urls: [missing])
        #expect(allMissing.isEmpty)
        #expect(model.artifactsNotice?.contains("не найден") == true)
    }

    @Test func addArtifactKeepsRecordInMemoryWhenMapSaveFails() throws {
        let folder = try tempDir("add-save-fail")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("файл.txt")
        try Data("x".utf8).write(to: file)
        let blocked = folder.appendingPathComponent("blocked")
        try Data("не папка".utf8).write(to: blocked)

        let (model, _) = makeModel()
        model.artifactsMapFileURL = blocked.appendingPathComponent("artifacts-map.json")
        let link = try #require(model.addArtifact(url: file))
        #expect(model.artifactsMap.entries[link.id] != nil)
        #expect(model.artifactsNotice?.contains("Не удалось сохранить") == true)
    }

    @Test func artifactsMapLoadsLazilyFromInjectedURL() throws {
        let folder = try tempDir("lazy-map")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("файл.txt")
        try Data("x".utf8).write(to: file)
        let id = UUID().uuidString
        let record = ArtifactRecord(id: id, title: "Файл", path: file.standardizedFileURL.path, added: 10)
        var map = ArtifactsMap()
        map.entries[id] = record
        let mapURL = folder.appendingPathComponent("artifacts-map.json")
        #expect(map.save(to: mapURL))

        let (model, _) = makeModel()
        model.artifactsMapFileURL = mapURL
        #expect(model.artifactsMap.entries.isEmpty)
        let loaded = try #require(model.artifactRecord(for: ArtifactLink(id: id, title: "Файл")))
        #expect(loaded == record)
        #expect(model.artifactsMap.entries.count == 1)
    }

    @Test func modelWithoutStoreOrURLWorksInMemory() throws {
        let folder = try tempDir("memory-only")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("файл.txt")
        try Data("data".utf8).write(to: file)

        let snapshot = DeskSnapshot.empty
        let model = DeskModel(
            snapshot: DeskSnapshot(
                cards: [WorkCard(id: "T-1", title: "Задача", column: .new, quadrant: 1)],
                decisions: [], answers: [:], tree: [],
                rates: snapshot.rates, settings: snapshot.settings
            ),
            store: nil
        )
        #expect(model.artifactsMapFileURL == nil)
        #expect(model.artifactsMapFile == nil)

        let link = try #require(model.addArtifact(url: file))
        #expect(model.artifactsNotice == nil)
        #expect(model.artifactsMap.entries.count == 1)
        #expect(model.bindArtifact(to: "T-1", link: link))
        #expect(model.snapshot.cards[0].artifacts == [link])
        let url = try #require(model.artifactURL(for: link))
        #expect(resolvedPath(url) == resolvedPath(file))
        #expect(model.artifactURL(for: ArtifactLink(id: UUID().uuidString, title: "Нет")) == nil)
        #expect(model.artifactsNotice == "Артефакт не найден")
    }

    // MARK: - Привязка к задаче

    @Test func bindAndUnbindTaskPersistAndKeepOtherFields() throws {
        let mail = TaskMail(id: "D-4", title: "Письмо")
        let letter = TaskLetterLink(rfcID: "a@b", subject: "Тема")
        let note = TaskNoteLink(noteID: "note-1", title: "Заметка")
        let (model, store) = makeModel(cards: [taskCard(mail: [mail], letters: [letter], notes: [note])])
        let link1 = ArtifactLink(id: UUID().uuidString, title: "Договор.pdf")
        let link2 = ArtifactLink(id: UUID().uuidString, title: "  Папка  ")

        #expect(model.bindArtifact(to: "T-1", link: link1))
        #expect(model.bindArtifact(to: "T-1", link: link1))
        #expect(model.card("T-1")?.artifacts == [link1])
        #expect(store.snapshot.cards[0].artifacts == [link1])
        let savesAfterFirst = store.saves
        #expect(model.bindArtifact(to: "T-1", link: link1))
        #expect(store.saves == savesAfterFirst)

        #expect(model.bindArtifact(to: "T-1", link: link2))
        let cleanLink2 = ArtifactLink(id: link2.id, title: "Папка")
        #expect(model.card("T-1")?.artifacts == [link1, cleanLink2])
        #expect(model.artifactLinks(for: try #require(model.card("T-1"))) == [link1, cleanLink2])
        #expect(model.artifactLinks(for: "T-1") == [link1, cleanLink2])
        let saved = try #require(store.snapshot.cards.first)
        #expect(saved.mail == [mail])
        #expect(saved.letters == [letter])
        #expect(saved.notes == [note])
        #expect(saved.title == "Задача")
        #expect(saved.description == "Описание")
        #expect(saved.branches == [TaskBranch(kind: .customer, name: "Ромашка")])
        #expect(saved.who == "Иван")
        #expect(saved.comments == 3)
        #expect(saved.column == .work)
        #expect(saved.quadrant == 2)

        let reopened = DeskModel(snapshot: store.snapshot, store: store)
        #expect(reopened.card("T-1")?.artifacts == [link1, cleanLink2])

        model.unbindArtifact(from: "T-1", artifactID: link1.id)
        #expect(model.card("T-1")?.artifacts == [cleanLink2])
        #expect(store.snapshot.cards[0].artifacts == [cleanLink2])
        #expect(model.card("T-1") != nil)
        #expect(model.card("T-1")?.mail == [mail])
        #expect(model.bindArtifact(to: "T-1", link: ArtifactLink(id: "не-uuid", title: "x")) == false)
        #expect(model.bindArtifact(to: "нет-такой", link: link1) == false)
    }

    // MARK: - Привязка к договору и узлу

    @Test func bindAndUnbindContractAndNodePersistAndIsolate() throws {
        let root = ContractNode(
            id: "c-1",
            kind: .contract,
            title: "Договор",
            children: [
                ContractNode(id: "c-2", kind: .amendment, title: "Доп"),
                ContractNode(id: "c-3", kind: .appendix, title: "Приложение"),
            ]
        )
        let (model, store) = makeModel(contracts: [root])
        let rootLink = ArtifactLink(id: UUID().uuidString, title: "Договор.pdf")
        let nodeLink = ArtifactLink(id: UUID().uuidString, title: "Доп.docx")

        #expect(model.bindArtifact(toContract: "c-1", link: rootLink))
        #expect(model.bindArtifact(toContract: "c-1", link: rootLink))
        #expect(model.bindArtifact(toContract: "c-1", nodeID: "c-2", link: nodeLink))
        let saves = store.saves
        #expect(model.bindArtifact(toContract: "c-1", nodeID: "c-2", link: nodeLink))
        #expect(store.saves == saves)

        let savedRoot = try #require(store.snapshot.contracts.first)
        #expect(savedRoot.artifacts == [rootLink])
        #expect(savedRoot.children[0].artifacts == [nodeLink])
        #expect(savedRoot.children[1].artifacts.isEmpty)
        #expect(savedRoot.id == "c-1")
        #expect(savedRoot.kind == .contract)
        #expect(savedRoot.title == "Договор")
        #expect(savedRoot.children.map(\.id) == ["c-2", "c-3"])
        #expect(savedRoot.children.map(\.kind) == [.amendment, .appendix])
        #expect(savedRoot.children.map(\.title) == ["Доп", "Приложение"])
        #expect(model.artifactLinks(for: try #require(model.contractNode("c-1"))) == [rootLink])
        #expect(model.artifactLinks(for: try #require(model.contractNode("c-2"))) == [nodeLink])

        let reopened = DeskModel(snapshot: store.snapshot, store: store)
        #expect(reopened.contractNode("c-1")?.artifacts == [rootLink])
        #expect(reopened.contractNode("c-2")?.artifacts == [nodeLink])
        #expect(reopened.contractNode("c-3")?.artifacts.isEmpty == true)

        let thirdLink = ArtifactLink(id: UUID().uuidString, title: "Третий.txt")
        #expect(model.bindArtifact(toContract: "c-2", nodeID: "c-3", link: thirdLink) == false)
        #expect(model.bindArtifact(toContract: "c-1", nodeID: "c-9", link: thirdLink) == false)
        #expect(model.bindArtifact(toContract: "c-9", link: thirdLink) == false)
        #expect(model.contractNode("c-3")?.artifacts.isEmpty == true)

        model.unbindArtifact(fromContract: "c-1", artifactID: rootLink.id)
        #expect(model.contractNode("c-1")?.artifacts.isEmpty == true)
        #expect(model.contractNode("c-2")?.artifacts == [nodeLink])
        model.unbindArtifact(fromContract: "c-1", nodeID: "c-2", artifactID: nodeLink.id)
        #expect(model.contractNode("c-2")?.artifacts.isEmpty == true)
        let savedAfter = try #require(store.snapshot.contracts.first)
        #expect(savedAfter.artifacts.isEmpty)
        #expect(savedAfter.children[0].artifacts.isEmpty)
        #expect(savedAfter.children.map(\.id) == ["c-2", "c-3"])
    }

    // MARK: - Разрешение ссылки

    @Test func artifactURLResolvesRefreshesAfterRenameAndReportsMissing() throws {
        let folder = try tempDir("resolve")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("старое имя.txt")
        try Data("old".utf8).write(to: file)
        let mapURL = folder.appendingPathComponent("support/artifacts-map.json")
        let (model, _) = makeModel(cards: [taskCard()])
        model.artifactsMapFileURL = mapURL
        let link = try #require(model.addArtifact(url: file))
        #expect(model.bindArtifact(to: "T-1", link: link))

        let first = try #require(model.artifactURL(for: link))
        #expect(resolvedPath(first) == resolvedPath(file))
        #expect(model.artifactsNotice == nil)
        let initial = try #require(model.artifactRecord(for: link))
        #expect(initial.kind == "public.plain-text")
        #expect(initial.size == 3)

        let moved = folder.appendingPathComponent("новое имя.txt")
        try FileManager.default.moveItem(at: file, to: moved)
        try Data("new content".utf8).write(to: moved)
        let resolved = try #require(model.artifactURL(for: link))
        #expect(resolvedPath(resolved) == resolvedPath(moved))
        #expect(model.artifactsNotice == nil)
        let refreshed = try #require(model.artifactRecord(for: link))
        #expect(resolvedPath(refreshed.path) == resolvedPath(moved))
        #expect(refreshed.title == "новое имя.txt")
        #expect(refreshed.size == 11)
        let savedMap = ArtifactsMap.load(from: mapURL)
        #expect(savedMap.record(id: link.id)?.title == "новое имя.txt")
        #expect(resolvedPath(try #require(savedMap.record(id: link.id)?.path)) == resolvedPath(moved))

        try FileManager.default.removeItem(at: moved)
        #expect(model.artifactURL(for: link) == nil)
        #expect(model.artifactsNotice?.contains("Файл не найден") == true)
        #expect(model.artifactRecord(for: link) != nil)
        #expect(model.card("T-1")?.artifacts == [link])
        #expect(model.artifactExists(link) == false)

        let unknown = ArtifactLink(id: UUID().uuidString, title: "Нет")
        #expect(model.artifactURL(for: unknown) == nil)
        #expect(model.artifactsNotice == "Артефакт не найден")
        #expect(model.artifactRecord(for: unknown) == nil)
    }

    // MARK: - Поиск

    @Test func searchArtifactsCallsCancelsIgnoresLateResponsesAndReportsErrors() throws {
        let (model, _) = makeModel()
        let fake = FakeArtifactSearch()
        model.useArtifacts(fake)
        let root = URL(fileURLWithPath: "/tmp/desk-search-root")
        let hit1 = ArtifactSearchHit(path: "/tmp/desk-search-root/первый.txt", name: "первый.txt")
        let hit2 = ArtifactSearchHit(path: "/tmp/desk-search-root/второй.txt", name: "второй.txt")

        #expect(fake.cancels == 0)
        model.searchArtifacts(query: "  отч  ", roots: [root])
        #expect(fake.calls.count == 1)
        #expect(fake.calls[0] == FakeArtifactSearch.Call(query: "отч", roots: [root], limit: 50))
        #expect(model.artifactsSearching)
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(fake.cancels == 0)

        model.searchArtifacts(query: "дог")
        #expect(fake.cancels == 1)
        #expect(fake.calls.count == 2)
        #expect(fake.calls[1].roots.isEmpty)
        #expect(model.artifactsSearching)

        // Поздний ответ первого запроса не применяется.
        fake.complete(0, with: .success([hit1]))
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearching)

        fake.complete(1, with: .success([hit2]))
        #expect(model.artifactsSearchHits == [hit2])
        #expect(model.artifactsSearching == false)
        #expect(model.artifactsSearchNotice == nil)

        model.searchArtifacts(query: "ошибка")
        fake.complete(2, with: .failure(.failed("Spotlight недоступен")))
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearching == false)
        #expect(model.artifactsSearchNotice?.contains("Не удалось выполнить поиск") == true)

        model.searchArtifacts(query: "долго")
        fake.complete(3, with: .failure(.timedOut))
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearchNotice?.contains("слишком много времени") == true)

        model.searchArtifacts(query: "отмена")
        #expect(model.artifactsSearching)
        model.cancelArtifactSearch()
        #expect(fake.cancels == 2)
        #expect(model.artifactsSearching == false)
        #expect(model.artifactsSearchHits.isEmpty)
        fake.complete(4, with: .success([hit1]))
        #expect(model.artifactsSearchHits.isEmpty)

        model.searchArtifacts(query: "текущая отмена")
        fake.complete(5, with: .failure(.cancelled))
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearchNotice?.contains("отменён") == true)
    }

    @Test func emptyQueryShowsRecentArtifactsWithoutSearch() throws {
        let folder = try tempDir("search-empty")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Недавний.txt")
        try Data("x".utf8).write(to: file)
        let (model, _) = makeModel()
        model.artifactsMapFileURL = folder.appendingPathComponent("artifacts-map.json")
        let link = try #require(model.addArtifact(url: file))
        let fake = FakeArtifactSearch()
        model.useArtifacts(fake)

        model.searchArtifacts(query: "   ")
        #expect(fake.calls.isEmpty)
        #expect(model.artifactsSearching == false)
        #expect(model.artifactsSearchHits.count == 1)
        #expect(model.artifactsSearchHits[0].name == link.title)
        #expect(model.artifactsSearchHits[0].path == file.standardizedFileURL.path)
        #expect(model.artifactsSearchNotice == nil)
    }

    @Test func searchWithoutSearchBackendDoesNotCrash() throws {
        let (model, _) = makeModel()
        model.searchArtifacts(query: "что-то")
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearching == false)
        #expect(model.artifactsSearchNotice?.contains("не подключён") == true)

        model.searchArtifacts(query: "")
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearching == false)

        let fake = FakeArtifactSearch()
        model.useArtifacts(fake)
        model.searchArtifacts(query: "файл")
        #expect(model.artifactsSearching)
        model.useArtifacts(nil)
        #expect(fake.cancels == 1)
        #expect(model.artifactsSearching == false)
        fake.complete(0, with: .success([ArtifactSearchHit(path: "/tmp/x.txt")]))
        #expect(model.artifactsSearchHits.isEmpty)
        model.searchArtifacts(query: "снова")
        #expect(model.artifactsSearchHits.isEmpty)
        #expect(model.artifactsSearchNotice?.contains("не подключён") == true)
    }
}
