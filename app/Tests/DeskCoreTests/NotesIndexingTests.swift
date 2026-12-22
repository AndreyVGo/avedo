import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class IndexFakeNotes: NotesStoring {
    var folders: [DeskNoteFolder] = []
    var notes: [DeskNoteSummary] = []
    var bodies: [String: String] = [:]
    var failIndex = false
    var deferIndex = false
    private(set) var loadCalls = 0
    private(set) var indexCalls: [(folderID: String, offset: Int, limit: Int)] = []
    private(set) var deferred: [(folderID: String, offset: Int, limit: Int, update: @MainActor (NotesIndexedBatch?) -> Void)] = []

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loadCalls += 1
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (DeskNoteBody?) -> Void) {
        update(nil)
    }

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        update(nil)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }

    func indexNotes(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    ) {
        indexCalls.append((folderID, offset, limit))
        if deferIndex {
            deferred.append((folderID, offset, limit, update))
            return
        }
        respond(folderID: folderID, offset: offset, limit: limit, update: update)
    }

    func respond(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    ) {
        if failIndex {
            update(nil)
            return
        }
        let items = notes
            .filter { $0.folderID == folderID }
            .sorted { $0.id < $1.id }
        let total = items.count
        guard offset < total else {
            update(NotesIndexedBatch(total: total, notes: []))
            return
        }
        let end = min(total, offset + limit)
        let slice = items[offset..<end].map { note in
            let text = note.protected
                ? ""
                : (bodies[note.id] ?? "Тело «\(note.title)»")
            return NotesIndexedNote(
                id: note.id,
                title: note.title,
                modified: note.modified,
                protected: note.protected,
                body: text
            )
        }
        update(NotesIndexedBatch(total: total, notes: Array(slice)))
    }

    func finishDeferred(at index: Int, with batch: NotesIndexedBatch?) {
        guard index < deferred.count else { return }
        deferred[index].update(batch)
    }
}

@MainActor
struct NotesIndexingTests {
    private func folder(
        id: String = "f1",
        account: String = "iCloud",
        name: String = "Заметки"
    ) -> DeskNoteFolder {
        DeskNoteFolder(id: id, account: account, name: name)
    }

    private func note(
        id: String,
        title: String,
        folder: DeskNoteFolder,
        modified: Double = 1_765_900_000,
        created: Double = 1_765_800_000,
        protected: Bool = false
    ) -> DeskNoteSummary {
        DeskNoteSummary(
            id: id,
            folderID: folder.id,
            account: folder.account,
            folderName: folder.name,
            title: title,
            created: created,
            modified: modified,
            protected: protected
        )
    }

    private func temporaryIndexURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-notes-indexing-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("notes-index.json")
    }

    private func openNotes(
        folders: [DeskNoteFolder] = [],
        notes: [DeskNoteSummary] = [],
        section: Section = .notes,
        indexFile: URL? = nil,
        batchLimit: Int = 150
    ) -> (model: DeskModel, gate: IndexFakeNotes) {
        let model = DeskModel.sample()
        model.notesIndexFileURL = indexFile ?? temporaryIndexURL()
        model.notesIndexBatchLimit = batchLimit
        let gate = IndexFakeNotes()
        gate.folders = folders
        gate.notes = notes
        model.use(gate)
        model.show(section: section)
        return (model, gate)
    }

    private func waitFor(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
        for _ in 0 ..< 200 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    @Test func startupDoesNotStartIndexing() {
        var snapshot = DeskSnapshot.sample()
        snapshot.settings.place = Place(section: .notes, taskLayout: .board, cardID: nil)
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.notesIndexFileURL = temporaryIndexURL()
        let gate = IndexFakeNotes()
        gate.folders = [folder()]
        gate.notes = [note(id: "n1", title: "План", folder: folder())]
        model.use(gate)
        #expect(gate.loadCalls == 0)
        #expect(gate.indexCalls.isEmpty)
        #expect(!model.notesIndexRunning)
        #expect(model.notesIndexDone == 0)
        #expect(model.notesIndexTotal == 0)

        model.show(section: .notes)
        #expect(gate.loadCalls == 1)
    }

    @Test func noStartInOtherSectionOrWithoutStore() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box)],
            section: .today
        )
        #expect(gate.loadCalls == 0)
        #expect(gate.indexCalls.isEmpty)
        #expect(!model.notesIndexRunning)

        let bare = DeskModel.sample()
        bare.notesIndexFileURL = temporaryIndexURL()
        bare.show(section: .notes)
        #expect(!bare.notesIndexRunning)
        #expect(bare.notesIndexTask == nil)
    }

    @Test func autoStartsOnlyAfterLoadShowsPicture() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "План", folder: box),
                note(id: "n2", title: "Отчёт", folder: box),
            ]
        )
        #expect(gate.loadCalls == 1)
        let started = await waitFor { model.notesIndexDone == 2 && !model.notesIndexRunning }
        #expect(started)
        #expect(model.notesIndexTotal == 2)
        #expect(model.notesIndexNotice == nil)
        #expect(gate.indexCalls.count == 1)
        #expect(gate.indexCalls.first?.folderID == "f1")
        #expect(gate.indexCalls.first?.offset == 0)
    }

    @Test func indexingFillsBodiesProgressAndSearch() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "План", folder: box, modified: 100),
                note(id: "n2", title: "Рецепты", folder: box, modified: 200),
                note(id: "n3", title: "Отчёт", folder: box, modified: 300),
            ]
        )
        gate.bodies["n2"] = "Секретный ингредиент — соль"
        let done = await waitFor { model.notesIndexDone == 3 && !model.notesIndexRunning }
        #expect(done)
        #expect(model.notesIndexTotal == 3)
        #expect(model.notesIndexNotice == nil)
        #expect(model.notesIndexEntries["n1"]?.body == "Тело «План»")
        #expect(model.notesIndexEntries["n2"]?.body == "Секретный ингредиент — соль")
        #expect(model.notesIndexEntries["n3"]?.body == "Тело «Отчёт»")
        let entry = model.notesIndexEntries["n2"]
        #expect(entry?.folderID == "f1")
        #expect(entry?.folderName == "Заметки")
        #expect(entry?.account == "iCloud")
        #expect(entry?.title == "Рецепты")
        #expect(entry?.modified == 200)
        #expect(entry?.protected == false)
        #expect(entry?.bodyDate != nil)
        #expect(model.searchNotes(query: "секретный").map(\.id) == ["n2"])
        #expect(model.searchNotes(query: "ингредиент").map(\.id) == ["n2"])
        #expect(model.searchNotes(query: "план").map(\.id) == ["n1"])
        #expect(model.searchNotes(query: "отчёт").map(\.id) == ["n3"])
    }

    @Test func indexingFetchesFoldersInBatchesByOffset() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: (1 ... 5).map { note(id: "n\($0)", title: "Заметка \($0)", folder: box) },
            batchLimit: 2
        )
        let done = await waitFor { model.notesIndexDone == 5 && !model.notesIndexRunning }
        #expect(done)
        #expect(model.notesIndexTotal == 5)
        #expect(gate.indexCalls.map(\.offset) == [0, 2, 4])
        #expect(gate.indexCalls.map(\.limit) == [2, 2, 2])
        #expect(gate.indexCalls.allSatisfy { $0.folderID == "f1" })
        #expect(model.notesIndexEntries.count == 5)
    }

    @Test func multipleFoldersAndDuplicateIDsCountOnce() async {
        let first = folder(id: "f1", name: "Первая")
        let second = folder(id: "f2", name: "Вторая")
        let (model, gate) = openNotes(
            folders: [first, second],
            notes: [
                note(id: "n1", title: "План", folder: first),
                note(id: "n1", title: "План", folder: first),
                note(id: "n2", title: "Отчёт", folder: first),
                note(id: "n3", title: "Письмо", folder: second),
            ]
        )
        let done = await waitFor { model.notesIndexDone == 3 && !model.notesIndexRunning }
        #expect(done)
        #expect(model.notesIndexTotal == 3)
        #expect(Set(gate.indexCalls.map(\.folderID)) == ["f1", "f2"])
        #expect(model.notesIndexEntries["n1"]?.folderID == "f1")
        #expect(model.notesIndexEntries["n2"]?.folderID == "f1")
        #expect(model.notesIndexEntries["n3"]?.folderID == "f2")
    }

    @Test func secondRunSkipsFreshNotesWithoutExtraCalls() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "План", folder: box, modified: 100),
                note(id: "n2", title: "Отчёт", folder: box, modified: 200),
            ]
        )
        let done = await waitFor { model.notesIndexDone == 2 && !model.notesIndexRunning }
        #expect(done)
        let calls = gate.indexCalls.count
        #expect(calls == 1)
        let bodiesBefore = model.notesIndexEntries

        model.startNotesIndexing()
        #expect(!model.notesIndexRunning)
        #expect(gate.indexCalls.count == calls)

        model.loadNotes(force: true)
        try? await Task.sleep(nanoseconds: 60_000_000)
        #expect(gate.indexCalls.count == calls)
        #expect(!model.notesIndexRunning)
        #expect(model.notesIndexEntries == bodiesBefore)
    }

    @Test func changedModifiedNoteIsReindexed() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 100)]
        )
        let first = await waitFor { model.notesIndexDone == 1 && !model.notesIndexRunning }
        #expect(first)
        #expect(model.notesIndexEntries["n1"]?.body == "Тело «План»")
        let calls = gate.indexCalls.count

        gate.notes[0].modified = 500
        gate.bodies["n1"] = "Обновлённое тело"
        model.loadNotes(force: true)
        let second = await waitFor {
            model.notesIndexEntries["n1"]?.body == "Обновлённое тело" && !model.notesIndexRunning
        }
        #expect(second)
        #expect(gate.indexCalls.count == calls + 1)
        #expect(model.notesIndexEntries["n1"]?.modified == 500)
    }

    @Test func protectedNoteStoresNoBodyAndSkipsFresh() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "Секретная", folder: box, protected: true)]
        )
        let done = await waitFor { model.notesIndexDone == 1 && !model.notesIndexRunning }
        #expect(done)
        let entry = model.notesIndexEntries["n1"]
        #expect(entry?.protected == true)
        #expect(entry?.body == "")
        #expect(entry?.bodyDate == nil)
        #expect(model.searchNotes(query: "секрет").map(\.id) == ["n1"])
        #expect(model.searchNotes(query: "тело").isEmpty)
        let calls = gate.indexCalls.count
        model.startNotesIndexing()
        #expect(gate.indexCalls.count == calls)
    }

    @Test func indexErrorShowsNoticeKeepsOldEntriesAndStops() async throws {
        let box = folder()
        let indexURL = temporaryIndexURL()
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old: [String: NotesIndexEntry] = [
            "n1": NotesIndexEntry(
                id: "n1",
                folderID: "f1",
                account: "iCloud",
                folderName: "Заметки",
                title: "Старое имя",
                created: 1,
                modified: 100,
                protected: false,
                body: "Старое тело"
            ),
        ]
        try JSONEncoder().encode(old).write(to: indexURL)
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 200)],
            indexFile: indexURL
        )
        gate.failIndex = true
        // Перезапуск после загрузки, т.к. старый индекс устарел.
        let failed = await waitFor { model.notesIndexNotice != nil && !model.notesIndexRunning }
        #expect(failed)
        #expect(model.notesIndexNotice?.contains("Не удалось проиндексировать") == true)
        #expect(model.notesIndexEntries["n1"]?.body == "Старое тело")
        #expect(model.notesIndexEntries["n1"]?.modified == 100)
        #expect(model.notesIndexEntries["n1"]?.title == "Старое имя")
        let calls = gate.indexCalls.count
        #expect(calls >= 1)
        try? await Task.sleep(nanoseconds: 60_000_000)
        #expect(gate.indexCalls.count == calls)
        #expect(!model.notesIndexRunning)
    }

    @Test func leavingSectionCancelsAndIgnoresStaleBatch() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box)]
        )
        gate.deferIndex = true
        // Индексация уже стартовала при загрузке; дожидаемся отложенного вызова.
        let pending = await waitFor { gate.deferred.count == 1 && model.notesIndexRunning }
        #expect(pending)
        #expect(model.notesIndexTotal == 1)

        model.show(section: .today)
        #expect(!model.notesIndexRunning)
        gate.finishDeferred(at: 0, with: NotesIndexedBatch(
            total: 1,
            notes: [NotesIndexedNote(id: "n1", title: "План", modified: 1_765_900_000, body: "Старое")]
        ))
        try? await Task.sleep(nanoseconds: 60_000_000)
        #expect(model.notesIndexEntries["n1"] == nil)
    }

    @Test func forceRestartIgnoresOutdatedResponse() async {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box, modified: 100)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        // Первая загрузка уже стартовала с неотложенным ответом: откладываем
        // ответы, перезапуская индексацию с force.
        gate.deferIndex = true
        let firstPending = await waitFor { gate.deferred.count == 1 }
        #expect(firstPending)
        model.startNotesIndexing(force: true)
        let secondPending = await waitFor { gate.deferred.count == 2 }
        #expect(secondPending)

        gate.finishDeferred(at: 0, with: NotesIndexedBatch(
            total: 1,
            notes: [NotesIndexedNote(id: "n1", title: "План", modified: 100, body: "Старое")]
        ))
        try? await Task.sleep(nanoseconds: 60_000_000)
        #expect(model.notesIndexEntries["n1"] == nil)

        gate.finishDeferred(at: 1, with: NotesIndexedBatch(
            total: 1,
            notes: [NotesIndexedNote(id: "n1", title: "План", modified: 100, body: "Новое")]
        ))
        let finished = await waitFor { model.notesIndexEntries["n1"]?.body == "Новое" && !model.notesIndexRunning }
        #expect(finished)
        #expect(model.notesIndexEntries["n1"]?.body == "Новое")
    }

    @Test func reloadForceStopsOutdatedIndexing() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 100)]
        )
        gate.deferIndex = true
        let firstPending = await waitFor { gate.deferred.count == 1 && model.notesIndexRunning }
        #expect(firstPending)

        model.loadNotes(force: true)
        let secondPending = await waitFor { gate.deferred.count == 2 }
        #expect(secondPending)
        gate.finishDeferred(at: 0, with: NotesIndexedBatch(
            total: 1,
            notes: [NotesIndexedNote(id: "n1", title: "План", modified: 100, body: "Старое")]
        ))
        try? await Task.sleep(nanoseconds: 60_000_000)
        #expect(model.notesIndexEntries["n1"] == nil)

        gate.finishDeferred(at: 1, with: NotesIndexedBatch(
            total: 1,
            notes: [NotesIndexedNote(id: "n1", title: "План", modified: 100, body: "Новое")]
        ))
        let finished = await waitFor { model.notesIndexEntries["n1"]?.body == "Новое" && !model.notesIndexRunning }
        #expect(finished)
    }

    @Test func progressUpdatesPerBatchWhileRunning() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "Первая", folder: box, modified: 100),
                note(id: "n2", title: "Вторая", folder: box, modified: 200),
                note(id: "n3", title: "Третья", folder: box, modified: 300),
            ]
        )
        gate.deferIndex = true
        let firstPending = await waitFor { gate.deferred.count == 1 && model.notesIndexRunning }
        #expect(firstPending)
        #expect(model.notesIndexDone == 0)
        #expect(model.notesIndexTotal == 3)

        gate.finishDeferred(at: 0, with: NotesIndexedBatch(
            total: 3,
            notes: [
                NotesIndexedNote(id: "n1", title: "Первая", modified: 100, body: "Тело 1"),
                NotesIndexedNote(id: "n2", title: "Вторая", modified: 200, body: "Тело 2"),
            ]
        ))
        let secondPending = await waitFor {
            gate.deferred.count == 2 && model.notesIndexDone == 2 && model.notesIndexRunning
        }
        #expect(secondPending)
        #expect(model.notesIndexTotal == 3)
        #expect(model.notesIndexEntries["n1"]?.body == "Тело 1")
        #expect(model.notesIndexEntries["n2"]?.body == "Тело 2")
        #expect(gate.deferred[1].offset == 2)

        gate.finishDeferred(at: 1, with: NotesIndexedBatch(
            total: 3,
            notes: [NotesIndexedNote(id: "n3", title: "Третья", modified: 300, body: "Тело 3")]
        ))
        let finished = await waitFor { model.notesIndexDone == 3 && !model.notesIndexRunning }
        #expect(finished)
        #expect(model.notesIndexTotal == 3)
        #expect(model.notesIndexEntries["n3"]?.body == "Тело 3")
    }

    @Test func indexingPersistsToDiskThroughDebouncedWriter() async throws {
        let box = folder()
        let indexURL = temporaryIndexURL()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 100)],
            indexFile: indexURL
        )
        _ = gate
        let done = await waitFor { model.notesIndexDone == 1 && !model.notesIndexRunning }
        #expect(done)
        model.flushNotesIndex()
        let data = try Data(contentsOf: indexURL)
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: data)
        #expect(saved["n1"]?.body == "Тело «План»")
        #expect(saved["n1"]?.modified == 100)
        #expect(saved["n1"]?.bodyDate != nil)
    }

    @Test func longBodyIsTruncatedToLimit() async {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "Длинная", folder: box)]
        )
        gate.bodies["n1"] = String(repeating: "я", count: NotesIndex.bodyLimit + 500)
        let done = await waitFor { model.notesIndexDone == 1 && !model.notesIndexRunning }
        #expect(done)
        #expect(model.notesIndexEntries["n1"]?.body.count == NotesIndex.bodyLimit)
    }

    @Test func notesExchangeParsesIndexedBatchTolerantly() {
        let long = String(repeating: "a", count: NotesIndex.bodyLimit + 100)
        let json = """
        {
          "ok": true,
          "total": 4,
          "notes": [
            {"id": "n1", "title": "План", "modified": 100, "protected": false, "body": "Текст"},
            {"id": "n2", "name": "Секрет", "modificationDate": 200, "passwordProtected": true, "body": "Не должно попасть"},
            {"id": "n3", "body": "\(long)"},
            {"id": "n1", "title": "Дубль", "body": "Дубль"},
            {"title": "Без id"}
          ]
        }
        """
        let batch = NotesExchange.indexedBatch(from: json)
        #expect(batch?.total == 4)
        #expect(batch?.notes.map(\.id) == ["n1", "n2", "n3"])
        #expect(batch?.notes[0].title == "План")
        #expect(batch?.notes[0].modified == 100)
        #expect(batch?.notes[0].body == "Текст")
        #expect(batch?.notes[1].protected == true)
        #expect(batch?.notes[1].body == "")
        #expect(batch?.notes[1].title == "Секрет")
        #expect(batch?.notes[1].modified == 200)
        #expect(batch?.notes[2].body.count == NotesIndex.bodyLimit)
        #expect(NotesExchange.indexedBatch(from: "{\"ok\": false, \"notes\": []}") == nil)
        #expect(NotesExchange.indexedBatch(from: "не json") == nil)
    }

    @Test func notesScriptIndexSourceAndPayload() throws {
        let source = NotesScript.source
        for token in ["'index'", "indexOp", "folder.notes.plaintext()", "folder.notes.passwordProtected()", "40000"] {
            #expect(source.contains(token))
        }
        let payload = NotesScript.indexPayload(folderID: "f1", offset: 40, limit: 25)
        let object = try #require(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
        #expect(object["folderID"] as? String == "f1")
        #expect(object["offset"] as? Int == 40)
        #expect(object["limit"] as? Int == 25)
    }
}
