import Foundation
import Testing
@testable import AvedoCore

@MainActor
private final class FakeNotes: NotesStoring {
    var folders: [AvedoNoteFolder] = []
    var notes: [AvedoNoteSummary] = []
    var bodies: [String: AvedoNoteBody] = [:]
    var failLoad = false
    var failRead = false
    var failCreate = false
    var failShow = false
    var failUpdate = false
    var failDelete = false
    var failMove = false
    var failCreateFolder = false
    private(set) var loadCalls = 0
    private(set) var readCalls = 0
    private(set) var createCalls = 0
    private(set) var showCalls = 0
    private(set) var updateCalls = 0
    private(set) var deleteCalls = 0
    private(set) var moveCalls = 0
    private(set) var createFolderCalls = 0
    private(set) var reads: [String] = []
    private(set) var created: [(title: String, html: String, folderID: String?)] = []
    private(set) var shown: [String] = []
    private(set) var updates: [(id: String, title: String, html: String?)] = []
    private(set) var deleted: [String] = []
    private(set) var moves: [(id: String, folderID: String)] = []
    private(set) var folderCreations: [(name: String, account: String?)] = []
    var nextID = "new-1"

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loadCalls += 1
        if failLoad {
            update(nil)
            return
        }
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void) {
        readCalls += 1
        reads.append(id)
        if failRead {
            update(nil)
            return
        }
        if let body = bodies[id] {
            update(body)
            return
        }
        if let note = notes.first(where: { $0.id == id }) {
            update(AvedoNoteBody(
                id: note.id,
                title: note.title,
                plaintext: "Текст «\(note.title)»",
                html: "<p>Текст «\(note.title)»</p>",
                attachments: 0,
                summary: note
            ))
            return
        }
        update(nil)
    }

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        createCalls += 1
        created.append((title, html, folderID))
        if failCreate {
            update(nil)
            return
        }
        let folder = folders.first(where: { $0.id == folderID }) ?? folders.first
        let now = 1_800_000_000.0 + Double(notes.count)
        let summary = AvedoNoteSummary(
            id: nextID,
            folderID: folder?.id ?? "",
            account: folder?.account ?? "",
            folderName: folder?.name ?? "",
            title: title,
            created: now,
            modified: now,
            protected: false
        )
        notes.append(summary)
        update(summary)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        showCalls += 1
        shown.append(id)
        update(!failShow)
    }

    func update(id: String, title: String, html: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        updateCalls += 1
        updates.append((id, title, html))
        if failUpdate {
            update(nil)
            return
        }
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            update(nil)
            return
        }
        var summary = notes[index]
        summary.title = title
        summary.modified += 10
        notes[index] = summary
        if let html {
            let plain = NotesHTML.text(fromHTML: html)
            if var body = bodies[id] {
                body.title = title
                body.plaintext = plain
                body.html = html
                body.summary = summary
                bodies[id] = body
            } else {
                bodies[id] = AvedoNoteBody(
                    id: id,
                    title: title,
                    plaintext: plain,
                    html: html,
                    attachments: 0,
                    summary: summary
                )
            }
        } else if var body = bodies[id] {
            body.title = title
            body.summary = summary
            bodies[id] = body
        }
        update(summary)
    }

    func delete(id: String, update: @escaping @MainActor (Bool) -> Void) {
        deleteCalls += 1
        deleted.append(id)
        if failDelete {
            update(false)
            return
        }
        guard let index = notes.firstIndex(where: { $0.id == id }) else {
            update(false)
            return
        }
        notes.remove(at: index)
        bodies[id] = nil
        update(true)
    }

    func move(id: String, folderID: String, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        moveCalls += 1
        moves.append((id, folderID))
        if failMove {
            update(nil)
            return
        }
        guard let index = notes.firstIndex(where: { $0.id == id }),
              let folder = folders.first(where: { $0.id == folderID }) else {
            update(nil)
            return
        }
        var summary = notes[index]
        summary.folderID = folder.id
        summary.account = folder.account
        summary.folderName = folder.name
        summary.modified += 10
        notes[index] = summary
        if var body = bodies[id] {
            body.summary = summary
            bodies[id] = body
        }
        update(summary)
    }

    func createFolder(name: String, account: String?, update: @escaping @MainActor (AvedoNoteFolder?) -> Void) {
        createFolderCalls += 1
        folderCreations.append((name, account))
        if failCreateFolder {
            update(nil)
            return
        }
        let resolved = (account?.isEmpty == false ? account : nil) ?? folders.first?.account ?? "iCloud"
        let folder = AvedoNoteFolder(
            id: "f-new-\(folders.count + 1)",
            account: resolved,
            name: name
        )
        folders.append(folder)
        update(folder)
    }
}

@MainActor
struct NotesTests {
    private func folder(
        id: String = "f1",
        account: String = "iCloud",
        name: String = "Заметки"
    ) -> AvedoNoteFolder {
        AvedoNoteFolder(id: id, account: account, name: name)
    }

    private func note(
        id: String,
        title: String,
        folder: AvedoNoteFolder,
        modified: Double = 1_765_900_000,
        created: Double = 1_765_800_000,
        protected: Bool = false
    ) -> AvedoNoteSummary {
        AvedoNoteSummary(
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


    private func openNotes(
        folders: [AvedoNoteFolder] = [],
        notes: [AvedoNoteSummary] = [],
        section: Section = .notes,
        indexFile: URL? = nil
    ) -> (model: AvedoModel, gate: FakeNotes) {
        let model = AvedoModel.sample()
        model.notesIndexFileURL = indexFile ?? testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let gate = FakeNotes()
        gate.folders = folders
        gate.notes = notes
        model.use(gate)
        model.show(section: section)
        return (model, gate)
    }


    @Test func startupDoesNotReadNotes() {
        let model = AvedoModel.sample()
        model.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let gate = FakeNotes()
        gate.folders = [folder()]
        gate.notes = [note(id: "n1", title: "План", folder: folder())]
        model.use(gate)
        #expect(gate.loadCalls == 0)
        #expect(gate.readCalls == 0)
        #expect(model.notesLink == .notConnected)

        var snapshot = AvedoSnapshot.sample()
        snapshot.settings.place = Place(section: .notes, taskLayout: .board, cardID: nil)
        let stored = AvedoModel(snapshot: snapshot, store: nil)
        stored.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let second = FakeNotes()
        stored.use(second)
        #expect(second.loadCalls == 0)
        stored.show(section: .notes)
        #expect(second.loadCalls == 1)
    }

    @Test func otherSectionDoesNotTouchNotes() {
        let (model, gate) = openNotes(
            folders: [folder()],
            notes: [note(id: "n1", title: "План", folder: folder())],
            section: .today
        )
        #expect(gate.loadCalls == 0)
        model.loadNotes()
        #expect(gate.loadCalls == 0)
        #expect(model.notesLink == .notConnected)
    }

    @Test func loadShowsFoldersAndMetadataWithoutBodies() {
        let box = folder()
        let other = folder(id: "f2", name: "Работа")
        let (model, gate) = openNotes(
            folders: [box, other],
            notes: [
                note(id: "n1", title: "План", folder: box, modified: 10),
                note(id: "n2", title: "Отчёт", folder: other, modified: 20, protected: true),
            ]
        )
        guard case .connected(let picture) = model.notesLink else {
            Issue.record("заметки не загрузились")
            return
        }
        #expect(picture.folders.map(\.id) == ["f1", "f2"])
        #expect(picture.notes.map(\.id) == ["n2", "n1"])
        #expect(picture.notes[0].protected)
        #expect(gate.loadCalls == 1)
        #expect(gate.readCalls == 0)
        #expect(model.notesNote == nil)
    }

    @Test func missingStoreShowsDisconnectedWithoutCrash() {
        let model = AvedoModel.sample()
        model.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        model.show(section: .notes)
        #expect(model.notesLink == .notConnected)
        #expect(model.notesNoteNotice == "Заметки не подключены.")
        #expect(model.searchNotes(query: "").isEmpty)
        model.openNote("n1")
        #expect(model.notesNote == nil)
        #expect(model.notesNoteNotice == "Заметки не подключены.")
        #expect(model.createNote(title: "План", body: "Текст") == nil)
        model.showNoteInApp("n1")
        #expect(model.notesNoteNotice == "Заметки не подключены.")
    }

    @Test func loadFailureShowsNotice() {
        let (model, gate) = openNotes(folders: [folder()], notes: [note(id: "n1", title: "План", folder: folder())])
        gate.failLoad = true
        model.loadNotes(force: true)
        #expect(model.notesLink == .notConnected)
        #expect(model.notesNoteNotice?.contains("Не удалось прочитать") == true)
    }

    @Test func enteringSectionLoadsOnceWithinTTL() {
        let (model, gate) = openNotes(folders: [folder()], notes: [note(id: "n1", title: "План", folder: folder())])
        #expect(gate.loadCalls == 1)
        model.show(section: .notes)
        #expect(gate.loadCalls == 1)
        model.loadNotes()
        #expect(gate.loadCalls == 1)
        model.loadNotes(force: true)
        #expect(gate.loadCalls == 2)
    }

    @Test func searchWithoutIndexUsesPictureMetadata() {
        let box = folder()
        let work = folder(id: "f2", name: "Работа")
        let (model, _) = openNotes(
            folders: [box, work],
            notes: [
                note(id: "n1", title: "План отпуска", folder: box, modified: 10),
                note(id: "n2", title: "Отчёт по проекту", folder: work, modified: 30),
                note(id: "n3", title: "План проекта", folder: work, modified: 20),
            ]
        )
        #expect(model.notesIndexEntries.isEmpty)
        #expect(model.searchNotes(query: "").map(\.id) == ["n2", "n3", "n1"])
        #expect(model.searchNotes(query: "ПЛАН").map(\.id) == ["n3", "n1"])
        #expect(model.searchNotes(query: "проект").map(\.id) == ["n2", "n3"])
        #expect(model.searchNotes(query: "", folderID: "f2").map(\.id) == ["n2", "n3"])
        #expect(model.searchNotes(query: "отпуск", folderID: "f2").isEmpty)
    }

    @Test func searchUsesIndexedBodyAndFolderNameAndSortsByModified() {
        let box = folder(name: "Рецепты")
        let (model, _) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "Первое", folder: box, modified: 100),
                note(id: "n2", title: "Второе", folder: box, modified: 200),
            ]
        )
        model.notesIndexEntries["n1"] = NotesIndexEntry(
            id: "n1", folderID: "f1", account: "iCloud", folderName: "Рецепты",
            title: "Первое", created: 1, modified: 100, protected: false, body: "Секретный ингредиент — соль"
        )
        model.notesIndexEntries["n2"] = NotesIndexEntry(
            id: "n2", folderID: "f1", account: "iCloud", folderName: "Рецепты",
            title: "Второе", created: 1, modified: 200, protected: false, body: "Просто вода"
        )
        #expect(model.searchNotes(query: "секретный").map(\.id) == ["n1"])
        #expect(model.searchNotes(query: "рецепты").map(\.id) == ["n2", "n1"])
        #expect(model.searchNotes(query: "").map(\.id) == ["n2", "n1"])
    }

    @Test func openNoteReadsBodyCachesAndReopensWithoutExtraRead() async throws {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box, modified: 500)
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(folders: [box], notes: [summary], indexFile: indexURL)
        model.openNote("n1")
        #expect(gate.readCalls == 1)
        #expect(model.notesNote?.id == "n1")
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesIndexEntries["n1"]?.body == "Текст «План»")
        let written = await waitUntil { FileManager.default.fileExists(atPath: indexURL.path) }
        #expect(written)

        model.openNote("n1")
        #expect(gate.readCalls == 1)
        #expect(model.notesNote?.plaintext == "Текст «План»")

        let data = try Data(contentsOf: indexURL)
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: data)
        #expect(saved["n1"]?.title == "План")
        #expect(saved["n1"]?.folderName == "Заметки")
        #expect(saved["n1"]?.modified == 500)
        #expect(saved["n1"]?.bodyDate != nil)
    }

    @Test func notesIndexSaveCoalescesAndFlushesLatestSnapshot() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "Первая", folder: box, modified: 100),
                note(id: "n2", title: "Вторая", folder: box, modified: 200),
            ],
            indexFile: indexURL
        )
        model.openNote("n1")
        model.openNote("n2")
        #expect(gate.readCalls == 2)
        #expect(model.notesIndexEntries["n1"]?.body == "Текст «Первая»")
        #expect(model.notesIndexEntries["n2"]?.body == "Текст «Вторая»")
        model.flushNotesIndex()
        let data = try Data(contentsOf: indexURL)
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: data)
        #expect(saved["n1"]?.body == "Текст «Первая»")
        #expect(saved["n2"]?.body == "Текст «Вторая»")
    }

    @Test func openNoteShowsIndexedBodyWithoutStoreCall() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries: [String: NotesIndexEntry] = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
                title: "План", created: 1, modified: 500, protected: false, body: "Из индекса"
            ),
        ]
        try JSONEncoder().encode(entries).write(to: indexURL)
        let (model, gate) = openNotes(folders: [box], notes: [note(id: "n1", title: "План", folder: box, modified: 500)], indexFile: indexURL)
        #expect(model.notesIndexEntries["n1"]?.body == "Из индекса")
        model.openNote("n1")
        #expect(gate.readCalls == 0)
        #expect(model.notesNote?.plaintext == "Из индекса")
    }

    @Test func openNoteRereadsWhenModifiedChanged() {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box, modified: 900)
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(folders: [box], notes: [summary], indexFile: indexURL)
        model.notesIndexEntries["n1"] = NotesIndexEntry(
            id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "План", created: 1, modified: 100, protected: false, body: "Старое тело"
        )
        model.openNote("n1")
        #expect(gate.readCalls == 1)
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(model.notesIndexEntries["n1"]?.modified == 900)
    }

    @Test func openNoteFailureShowsNotice() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box], notes: [note(id: "n1", title: "План", folder: box)])
        gate.failRead = true
        model.openNote("n1")
        #expect(model.notesNote == nil)
        #expect(model.notesNoteLoading == false)
        #expect(model.notesNoteNotice?.contains("Не удалось прочитать") == true)
        #expect(gate.readCalls == 1)
    }

    @Test func createNoteRequiresTitleAndStore() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box])
        let empty = model.createNote(title: "   ", body: "Текст", folderID: "f1")
        #expect(empty == nil)
        #expect(gate.createCalls == 0)
        #expect(model.notesNoteNotice == "Впишите заголовок заметки.")
    }

    @Test func createNoteSuccessAddsOpensAndEscapesHTML() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box])
        let created = model.createNote(title: "  Смета  ", body: "a < b & c\nвторая \"строка\"", folderID: "f1")
        #expect(created?.id == "new-1")
        #expect(gate.createCalls == 1)
        #expect(gate.created.first?.title == "Смета")
        #expect(gate.created.first?.folderID == "f1")
        let html = gate.created.first?.html ?? ""
        #expect(html.contains("&lt;"))
        #expect(html.contains("&amp;"))
        #expect(html.contains("&quot;"))
        #expect(html.contains("<p>"))
        #expect(html.contains("</p>"))
        #expect(model.notesSelectedID == "new-1")
        #expect(model.notesNote?.id == "new-1")
        #expect(model.notesNote?.plaintext == "a < b & c\nвторая \"строка\"")
        #expect(model.notesNoteNotice == nil)
        guard case .connected(let picture) = model.notesLink else {
            Issue.record("заметки не подключены")
            return
        }
        #expect(picture.notes.contains(where: { $0.id == "new-1" }))
        #expect(model.notesIndexEntries["new-1"]?.title == "Смета")
        #expect(model.searchNotes(query: "строка").map(\.id) == ["new-1"])
    }

    @Test func createNoteFailureShowsNotice() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box])
        gate.failCreate = true
        let created = model.createNote(title: "План", body: "Текст", folderID: "f1")
        #expect(created == nil)
        #expect(gate.createCalls == 1)
        #expect(model.notesNoteNotice?.contains("Не удалось создать") == true)
        #expect(model.notesNote == nil)
    }

    @Test func createNoteWithoutStoreFails() {
        let model = AvedoModel.sample()
        model.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        model.show(section: .notes)
        let created = model.createNote(title: "План", body: "Текст")
        #expect(created == nil)
        #expect(model.notesNoteNotice == "Заметки не подключены.")
    }

    @Test func showNoteInAppReportsSuccessAndFailure() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box], notes: [note(id: "n1", title: "План", folder: box)])
        model.showNoteInApp("n1")
        #expect(gate.shown == ["n1"])
        #expect(gate.showCalls == 1)
        #expect(model.notesNoteNotice == nil)
        gate.failShow = true
        model.showNoteInApp("n1")
        #expect(model.notesNoteNotice?.contains("Не удалось открыть") == true)
    }

    @Test func oldIndexJSONReadsWithDefaults() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = """
        {
          "n1": {
            "id": "n1",
            "folderID": "f1",
            "account": "iCloud",
            "folderName": "Заметки",
            "title": "Старая запись",
            "created": 10,
            "modified": 20,
            "protected": false,
            "body": "Старый текст"
          }
        }
        """
        try Data(old.utf8).write(to: indexURL)
        let (model, _) = openNotes(folders: [box], notes: [note(id: "n1", title: "Старая запись", folder: box, modified: 20)], indexFile: indexURL)
        let entry = model.notesIndexEntries["n1"]
        #expect(entry?.body == "Старый текст")
        #expect(entry?.bodyDate == nil)
        #expect(entry?.attachments == nil)
        #expect(model.searchNotes(query: "старый").map(\.id) == ["n1"])
    }

    @Test func corruptIndexJSONIsIgnored() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ это не json".utf8).write(to: indexURL)
        let (model, gate) = openNotes(folders: [box], notes: [note(id: "n1", title: "План", folder: box)], indexFile: indexURL)
        #expect(model.notesIndexEntries.isEmpty)
        #expect(model.searchNotes(query: "план").map(\.id) == ["n1"])
        model.openNote("n1")
        #expect(gate.readCalls == 1)
        #expect(model.notesIndexEntries["n1"]?.body == "Текст «План»")
    }

    @Test func noStoreAndNoIndexFileDoesNotTouchDisk() {
        let model = AvedoModel.sample()
        let before = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("notes-index.json")
        let existed = before.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        model.show(section: .notes)
        _ = model.searchNotes(query: "слово")
        let after = before.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        #expect(existed == after)
    }

    @Test func notesHTMLHelpers() {
        #expect(NotesHTML.escape("a < b & \"c\" > 'd'") == "a &lt; b &amp; &quot;c&quot; &gt; &#39;d&#39;")
        let html = NotesHTML.html(fromPlain: "Первая <строка>\n\nВторая & строка")
        #expect(html == "<p>Первая &lt;строка&gt;</p><p><br></p><p>Вторая &amp; строка</p>")
        let text = NotesHTML.text(fromHTML: "<p>Первая &lt;строка&gt;</p><p>Вторая &amp; строка</p><br>Третья")
        #expect(text.contains("Первая <строка>"))
        #expect(text.contains("Вторая & строка"))
        #expect(text.contains("Третья"))
    }

    @Test func notesExchangeTolerantDecoding() {
        let pictureJSON = """
        {
          "folders": [
            {"id": "f1", "account": "iCloud", "name": "Заметки"},
            {"id": "f1", "account": "iCloud", "name": "Дубль"},
            {"name": "Без id"}
          ],
          "notes": [
            {"id": "n1", "folderID": "f1", "account": "iCloud", "folderName": "Заметки", "title": "Старая", "created": "10", "modified": 20, "passwordProtected": true},
            {"id": "n2", "folderID": "f1", "title": "Новая", "modified": 30},
            {"id": "n1", "folderID": "f1", "title": "Дубль"}
          ]
        }
        """
        guard let picture = NotesExchange.picture(from: pictureJSON) else {
            Issue.record("картина не разобралась")
            return
        }
        #expect(picture.folders.map(\.id) == ["f1"])
        #expect(picture.folders[0].name == "Заметки")
        #expect(picture.notes.map(\.id) == ["n2", "n1"])
        #expect(picture.notes[1].protected)
        #expect(picture.notes[1].created == 10)
        #expect(picture.notes[1].modified == 20)
        #expect(picture.notes[0].account == "")
        #expect(NotesExchange.picture(from: "не json") == nil)

        let bodyJSON = """
        {"id": "n1", "folderID": "f1", "account": "iCloud", "folderName": "Заметки",
         "title": "План", "created": 1, "modified": 2, "protected": false,
         "plaintext": "", "html": "<p>Привет &amp; пока</p>", "attachments": [{"a": 1}, {"a": 2}]}
        """
        let body = NotesExchange.body(from: bodyJSON, fallbackID: "n1")
        #expect(body?.id == "n1")
        #expect(body?.title == "План")
        #expect(body?.plaintext == "Привет & пока")
        #expect(body?.html == "<p>Привет &amp; пока</p>")
        #expect(body?.attachments == 2)
        let plainBody = NotesExchange.body(from: "{\"id\":\"n2\",\"plaintext\":\"Текст\"}")
        #expect(plainBody?.plaintext == "Текст")
        #expect(plainBody?.attachments == 0)
        #expect(NotesExchange.body(from: "{}", fallbackID: "fallback")?.id == "fallback")

        let summary = NotesExchange.summary(from: "{\"id\":\"n3\",\"name\":\"Заголовок\",\"modified\": 7}")
        #expect(summary?.title == "Заголовок")
        #expect(summary?.modified == 7)
        #expect(NotesExchange.boolValue("true"))
        #expect(!NotesExchange.boolValue(""))
    }

    @Test func notesScriptCreatePayload() {
        let payload = NotesScript.createPayload(title: "План", html: "<p>Текст</p>", folderID: "f1")
        let data = Data(payload.utf8)
        let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["title"] as? String == "План")
        #expect(object?["html"] as? String == "<p>Текст</p>")
        #expect(object?["folderID"] as? String == "f1")
    }

    @Test func notesIndexTrimsToLimit() {
        var entries: [String: NotesIndexEntry] = [:]
        for index in 0 ..< (NotesIndex.limit + 5) {
            let id = "n\(index)"
            entries[id] = NotesIndexEntry(
                id: id, folderID: "f1", account: "iCloud", folderName: "Заметки",
                title: "Заметка \(index)", created: 1, modified: Double(index), protected: false, body: "текст"
            )
        }
        let trimmed = NotesIndex.trimmed(entries)
        #expect(trimmed.count == NotesIndex.keep)
        #expect(trimmed["n\(NotesIndex.limit + 4)"] != nil)
        #expect(trimmed["n0"] == nil)
    }

    @Test func legacySectionsStillWork() {
        let model = AvedoModel.sample()
        model.show(section: .mail)
        #expect(model.place.section == .mail)
        model.show(section: .calendar)
        #expect(model.place.section == .calendar)
    }

    @Test func asyncLoadKeepsLoadingStateUntilCallback() async {
        let model = AvedoModel.sample()
        model.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let deferred = DeferredNotes()
        model.use(deferred)
        model.show(section: .notes)
        #expect(model.notesLoading)
        #expect(deferred.loads == 1)
        deferred.finishLoad(NotesPicture(folders: [folder()], notes: [note(id: "n1", title: "План", folder: folder())]))
        let done = await waitUntil { !model.notesLoading }
        #expect(done)
        #expect(model.notesPicture?.notes.count == 1)
    }

    @Test func updateNoteTitleOnlyDoesNotSendHTMLAndKeepsBody() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        #expect(model.notesNote?.plaintext == "Текст «План»")
        var completed: Bool?
        model.updateNote(id: "n1", title: "  Новый план  ", body: model.notesNote?.plaintext) { ok in
            completed = ok
        }
        #expect(completed == true)
        #expect(gate.updateCalls == 1)
        #expect(gate.updates.first?.id == "n1")
        #expect(gate.updates.first?.title == "Новый план")
        #expect(gate.updates.first?.html == nil)
        #expect(model.notesNote?.title == "Новый план")
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesNoteLoading == false)
        #expect(model.notesPicture?.notes.first?.title == "Новый план")
        #expect(model.notesIndexEntries["n1"]?.title == "Новый план")
        #expect(model.notesIndexEntries["n1"]?.body == "Текст «План»")
        #expect(model.searchNotes(query: "новый").map(\.id) == ["n1"])
        model.flushNotesIndex()
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: Data(contentsOf: indexURL))
        #expect(saved["n1"]?.title == "Новый план")
        #expect(saved["n1"]?.body == "Текст «План»")
    }

    @Test func updateNoteBodySendsEscapedHTMLAndUpdatesIndex() {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        let text = "a < b & \"c\"\nвторая"
        model.updateNote(id: "n1", title: "План", body: text)
        #expect(gate.updateCalls == 1)
        let html = gate.updates.first?.html ?? ""
        #expect(html.contains("&lt;"))
        #expect(html.contains("&amp;"))
        #expect(html.contains("&quot;"))
        #expect(html.contains("<p>"))
        #expect(model.notesNote?.plaintext == text)
        #expect(model.notesNote?.html?.contains("&lt;") == true)
        #expect(model.notesNote?.title == "План")
        #expect(model.notesIndexEntries["n1"]?.body == text)
        #expect(model.notesNoteNotice == nil)
        #expect(model.searchNotes(query: "вторая").map(\.id) == ["n1"])
    }

    @Test func updateNoteChangedFlagForcesBodyHTML() {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)]
        )
        model.openNote("n1")
        let same = model.notesNote?.plaintext ?? ""
        model.updateNote(id: "n1", title: "План", body: same)
        #expect(gate.updates.last?.html == nil)
        model.updateNote(id: "n1", title: "План", body: same, changed: true)
        #expect(gate.updateCalls == 2)
        #expect(gate.updates.last?.html != nil)
    }

    @Test func updateNoteEmptyTitleShowsNoticeWithoutStoreCall() {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)]
        )
        model.openNote("n1")
        var completed: Bool?
        model.updateNote(id: "n1", title: "   ", body: "Текст") { ok in completed = ok }
        #expect(completed == false)
        #expect(gate.updateCalls == 0)
        #expect(model.notesNoteNotice == "Впишите заголовок заметки.")
        #expect(model.notesNote?.title == "План")
    }

    @Test func updateNoteProtectedIsRefused() {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "Секрет", folder: box, protected: true)]
        )
        var completed: Bool?
        model.updateNote(id: "n1", title: "Новое имя", body: "Текст") { ok in completed = ok }
        #expect(completed == false)
        #expect(gate.updateCalls == 0)
        #expect(model.notesNoteNotice?.contains("Защищённую") == true)
        #expect(model.notesPicture?.notes.first?.title == "Секрет")
    }

    @Test func updateNoteRefusesFormattedNoteAndDoesNotCallStore() {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box, modified: 500)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1",
            title: "План",
            plaintext: "Жирный",
            html: "<div><b>Жирный</b></div>",
            attachments: 0,
            summary: summary
        )
        model.openNote("n1")
        #expect(model.notesNote?.html?.contains("<b>") == true)
        var completed: Bool?
        model.updateNote(id: "n1", title: "Новое имя", body: "Простой текст") { ok in completed = ok }
        #expect(completed == false)
        #expect(gate.updateCalls == 0)
        #expect(model.notesNote?.title == "План")
        #expect(model.notesNote?.plaintext == "Жирный")
        #expect(model.notesNoteNotice == deskLocalized("Заметка содержит вложения или форматирование — откройте её в «Заметках»."))
    }

    @Test func updateNoteRefusesUnknownHTMLWithoutStoreCall() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries: [String: NotesIndexEntry] = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
                title: "План", created: 1, modified: 500, protected: false,
                body: "Из индекса"
            ),
        ]
        try JSONEncoder().encode(entries).write(to: indexURL)
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        #expect(gate.readCalls == 0)
        #expect(model.notesNote?.html == nil)
        var completed: Bool?
        model.updateNote(id: "n1", title: "Новое имя", body: "Новый текст") { ok in completed = ok }
        #expect(completed == false)
        #expect(gate.updateCalls == 0)
        #expect(model.notesNoteNotice == deskLocalized("Форматирование заметки не проверено — откройте её в «Заметках»."))
    }

    @Test func prepareNoteForEditingReadsHTMLBeforeEditing() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries: [String: NotesIndexEntry] = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
                title: "План", created: 1, modified: 500, protected: false,
                body: "Из индекса"
            ),
        ]
        try JSONEncoder().encode(entries).write(to: indexURL)
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        #expect(model.notesNote?.html == nil)
        var fresh: AvedoNoteBody?
        model.prepareNoteForEditing("n1") { body in fresh = body }
        #expect(gate.readCalls == 1)
        #expect(fresh?.html == "<p>Текст «План»</p>")
        #expect(model.notesNote?.html != nil)
        #expect(model.notesNoteNotice == nil)
    }

    @Test func updateNoteFailureKeepsDataAndSelection() {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)]
        )
        model.openNote("n1")
        gate.failUpdate = true
        var completed: Bool?
        model.updateNote(id: "n1", title: "Новое имя", body: "Новый текст") { ok in completed = ok }
        #expect(completed == false)
        #expect(model.notesNoteNotice?.contains("Не удалось изменить") == true)
        #expect(model.notesNote?.title == "План")
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesPicture?.notes.first?.title == "План")
        #expect(model.notesIndexEntries["n1"]?.title == "План")
        #expect(model.notesNoteLoading == false)
    }

    @Test func deleteNoteSuccessRemovesFromListIndexAndSelection() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(
            folders: [box],
            notes: [
                note(id: "n1", title: "Первая", folder: box, modified: 100),
                note(id: "n2", title: "Вторая", folder: box, modified: 200),
            ],
            indexFile: indexURL
        )
        model.openNote("n1")
        var completed: Bool?
        model.deleteNote(id: "n1") { ok in completed = ok }
        #expect(completed == true)
        #expect(gate.deleteCalls == 1)
        #expect(gate.deleted == ["n1"])
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesPicture?.notes.map(\.id) == ["n2"])
        #expect(model.notesIndexEntries["n1"] == nil)
        #expect(model.notesNote == nil)
        #expect(model.notesSelectedID == nil)
        #expect(model.notesNoteLoading == false)
        model.flushNotesIndex()
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: Data(contentsOf: indexURL))
        #expect(saved["n1"] == nil)
    }

    @Test func deleteNoteFailureKeepsNoteAndShowsNotice() {
        let box = folder()
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)]
        )
        model.openNote("n1")
        gate.failDelete = true
        var completed: Bool?
        model.deleteNote(id: "n1") { ok in completed = ok }
        #expect(completed == false)
        #expect(model.notesNoteNotice?.contains("Не удалось удалить") == true)
        #expect(model.notesPicture?.notes.map(\.id) == ["n1"])
        #expect(model.notesNote?.id == "n1")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNoteLoading == false)
    }

    @Test func moveNoteSuccessUpdatesFolderInListIndexAndNote() throws {
        let box = folder()
        let work = folder(id: "f2", name: "Работа")
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let (model, gate) = openNotes(
            folders: [box, work],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        var completed: Bool?
        model.moveNote(id: "n1", folderID: "f2") { ok in completed = ok }
        #expect(completed == true)
        #expect(gate.moveCalls == 1)
        #expect(gate.moves.first?.id == "n1")
        #expect(gate.moves.first?.folderID == "f2")
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesPicture?.notes.first?.folderID == "f2")
        #expect(model.notesPicture?.notes.first?.folderName == "Работа")
        #expect(model.notesNote?.summary?.folderID == "f2")
        #expect(model.notesNote?.summary?.folderName == "Работа")
        #expect(model.notesIndexEntries["n1"]?.folderID == "f2")
        #expect(model.notesIndexEntries["n1"]?.folderName == "Работа")
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(model.notesSelectedID == "n1")
        model.flushNotesIndex()
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: Data(contentsOf: indexURL))
        #expect(saved["n1"]?.folderID == "f2")
        #expect(saved["n1"]?.folderName == "Работа")
    }

    @Test func moveNoteFailureKeepsFolderAndShowsNotice() {
        let box = folder()
        let work = folder(id: "f2", name: "Работа")
        let (model, gate) = openNotes(
            folders: [box, work],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)]
        )
        model.openNote("n1")
        gate.failMove = true
        var completed: Bool?
        model.moveNote(id: "n1", folderID: "f2") { ok in completed = ok }
        #expect(completed == false)
        #expect(model.notesNoteNotice?.contains("Не удалось переместить") == true)
        #expect(model.notesPicture?.notes.first?.folderID == "f1")
        #expect(model.notesNote?.summary?.folderID == "f1")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNoteLoading == false)
    }

    @Test func createNoteFolderSuccessEmptyAndFailure() {
        let box = folder()
        let (model, gate) = openNotes(folders: [box])
        var completedFolder: AvedoNoteFolder?
        let created = model.createNoteFolder(name: "  Проекты  ", account: "iCloud") { folder in
            completedFolder = folder
        }
        #expect(created?.name == "Проекты")
        #expect(completedFolder?.name == "Проекты")
        #expect(gate.createFolderCalls == 1)
        #expect(gate.folderCreations.first?.name == "Проекты")
        #expect(gate.folderCreations.first?.account == "iCloud")
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesFolders.contains(where: { $0.id == created?.id && $0.name == "Проекты" }))

        let empty = model.createNoteFolder(name: "   ")
        #expect(empty == nil)
        #expect(gate.createFolderCalls == 1)
        #expect(model.notesNoteNotice == "Впишите название папки.")

        gate.failCreateFolder = true
        var failed: AvedoNoteFolder?
        let none = model.createNoteFolder(name: "Работа") { folder in failed = folder }
        #expect(none == nil)
        #expect(failed == nil)
        #expect(gate.createFolderCalls == 2)
        #expect(model.notesNoteNotice?.contains("Не удалось создать папку") == true)
        #expect(!model.notesFolders.contains(where: { $0.name == "Работа" }))
    }

    @Test func notesScriptV2PayloadsAndSource() {
        let payload = NotesScript.updatePayload(id: "n1", title: "План", html: nil)
        let titleOnly = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
        #expect(titleOnly?["id"] as? String == "n1")
        #expect(titleOnly?["title"] as? String == "План")
        #expect(titleOnly?["html"] == nil)
        let withBody = NotesScript.updatePayload(id: "n1", title: "План", html: "<p>Текст</p>")
        let withHTML = try? JSONSerialization.jsonObject(with: Data(withBody.utf8)) as? [String: Any]
        #expect(withHTML?["html"] as? String == "<p>Текст</p>")
        let folderPayload = NotesScript.folderPayload(name: "Проекты", account: "iCloud")
        let folderObject = try? JSONSerialization.jsonObject(with: Data(folderPayload.utf8)) as? [String: Any]
        #expect(folderObject?["name"] as? String == "Проекты")
        #expect(folderObject?["account"] as? String == "iCloud")

        let source = NotesScript.source
        for token in ["'update'", "'delete'", "'move'", "'createFolder'", "Notes.delete", "Notes.move", "new: 'folder'"] {
            #expect(source.contains(token))
        }
    }

    @Test func notesExchangeFolderParsing() {
        let direct = NotesExchange.folder(from: "{\"id\":\"f9\",\"account\":\"iCloud\",\"name\":\"Проекты\"}")
        #expect(direct?.id == "f9")
        #expect(direct?.name == "Проекты")
        #expect(direct?.account == "iCloud")
        let nested = NotesExchange.folder(from: "{\"folder\":{\"id\":\"f10\",\"name\":\"Вложенная\",\"parentID\":\"f1\"}}")
        #expect(nested?.id == "f10")
        #expect(nested?.parentID == "f1")
        #expect(NotesExchange.folder(from: "{}") == nil)
        #expect(NotesExchange.folder(from: "не json") == nil)
    }

    @Test func notesExchangeAttachmentItems() {
        let zero = NotesExchange.body(from: """
        {"id":"n0","plaintext":"Без вложений","attachments":0,"attachmentItems":[]}
        """)
        #expect(zero?.attachments == 0)
        #expect(zero?.attachmentItems.isEmpty == true)

        let protectedNote = NotesExchange.body(from: """
        {"id":"p1","title":"Секрет","protected":true,"plaintext":"","attachments":0,"attachmentItems":[]}
        """)
        #expect(protectedNote?.summary?.protected == true)
        #expect(protectedNote?.attachments == 0)
        #expect(protectedNote?.attachmentItems.isEmpty == true)

        let one = NotesExchange.body(from: """
        {"id":"n1","plaintext":"Договор","attachments":1,
         "attachmentItems":[{"id":"a1","name":" Договор.pdf ","contentIdentifier":"cid-1","contentType":"application/pdf","url":"file:///tmp/x"}]}
        """)
        #expect(one?.attachments == 1)
        #expect(one?.attachmentItems.count == 1)
        #expect(one?.attachmentItems.first?.id == "a1")
        #expect(one?.attachmentItems.first?.name == "Договор.pdf")
        #expect(one?.attachmentItems.first?.contentIdentifier == "cid-1")
        #expect(one?.attachmentItems.first?.contentType == "application/pdf")
        #expect(one?.attachmentItems.first?.url == "file:///tmp/x")

        let two = NotesExchange.body(from: """
        {"id":"n2","plaintext":"Скан","attachments":2,
         "attachmentItems":[
           {"name":"","contentIdentifier":"cid-scan","contentType":"","url":""},
           {"id":"a2","name":"Смета.xlsx","contentIdentifier":"","contentType":"","url":""}
         ]}
        """)
        #expect(two?.attachments == 2)
        #expect(two?.attachmentItems.count == 2)
        #expect(two?.attachmentItems[0].name == "")
        #expect(two?.attachmentItems[0].id == nil)
        #expect(two?.attachmentItems[0].contentIdentifier == "cid-scan")
        #expect(two?.attachmentItems[0].contentType == nil)
        #expect(two?.attachmentItems[0].url == nil)
        #expect(two?.attachmentItems[1].name == "Смета.xlsx")
        #expect(two?.attachmentItems[1].contentIdentifier == nil)

        let nested = NotesExchange.body(from: """
        {"note":{"id":"n3","plaintext":"Вложенный"},"attachments":1,"attachmentItems":[{"name":"Файл.pdf"}]}
        """)
        #expect(nested?.attachments == 1)
        #expect(nested?.attachmentItems.map(\.name) == ["Файл.pdf"])

        let constructed = AvedoNoteBody(
            id: "x", title: "", plaintext: "", attachments: 0,
            attachmentItems: [AvedoNoteAttachment(name: "A"), AvedoNoteAttachment(name: "B")]
        )
        #expect(constructed.attachments == 2)
    }

    @Test func notesExchangeBrokenAndLegacyAttachments() {
        let broken = NotesExchange.body(from: """
        {"id":"n3","plaintext":"Тело","attachments":3,
         "attachmentItems":[null,"строка",5,{},{"name":"   ","id":"","contentIdentifier":""},{"name":"Файл.txt"},{"id":"a9"}]}
        """)
        #expect(broken?.plaintext == "Тело")
        #expect(broken?.attachments == 3)
        #expect(broken?.attachmentItems.map(\.name) == ["Файл.txt", ""])
        #expect(broken?.attachmentItems.last?.id == "a9")

        let invalid = NotesExchange.body(from: """
        {"id":"n4","plaintext":"Тело","attachments":1,"attachmentItems":"нет"}
        """)
        #expect(invalid?.plaintext == "Тело")
        #expect(invalid?.attachments == 1)
        #expect(invalid?.attachmentItems.isEmpty == true)

        let legacy = NotesExchange.body(from: """
        {"id":"n5","plaintext":"Старый","attachments":2}
        """)
        #expect(legacy?.attachments == 2)
        #expect(legacy?.attachmentItems.isEmpty == true)

        let oldArray = NotesExchange.body(from: """
        {"id":"n6","plaintext":"Массив","attachments":[{"a":1}, {"name":"Старое имя"}]}
        """)
        #expect(oldArray?.attachments == 2)
        #expect(oldArray?.attachmentItems.map(\.name) == ["Старое имя"])

        let mismatch = NotesExchange.body(from: """
        {"id":"n7","plaintext":"Расхождение","attachments":1,
         "attachmentItems":[{"name":"A"},{"name":"B"}]}
        """)
        #expect(mismatch?.attachments == 2)
        #expect(mismatch?.attachmentItems.count == 2)

        let noCount = NotesExchange.body(from: """
        {"id":"n8","plaintext":"Без числа","attachmentItems":[{"name":"A"}]}
        """)
        #expect(noCount?.attachments == 1)
    }

    @Test func openNoteKeepsAttachmentItemsAndIndexStoresOnlyCount() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        let summary = note(id: "n1", title: "С вложениями", folder: box, modified: 500)
        let (model, gate) = openNotes(folders: [box], notes: [summary], indexFile: indexURL)
        let items = [
            AvedoNoteAttachment(id: "a1", name: "Договор.pdf", contentIdentifier: "cid-1", contentType: "application/pdf"),
            AvedoNoteAttachment(id: "a2", name: "", contentIdentifier: "cid-2"),
        ]
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1",
            title: "С вложениями",
            plaintext: "Текст с вложениями",
            html: "<p>Текст с вложениями</p>",
            attachments: items.count,
            summary: summary,
            attachmentItems: items
        )
        model.openNote("n1")
        #expect(model.notesNote?.attachments == 2)
        #expect(model.notesNote?.attachmentItems == items)
        #expect(model.notesIndexEntries["n1"]?.attachments == 2)
        model.flushNotesIndex()
        let raw = try String(contentsOf: indexURL, encoding: .utf8)
        #expect(!raw.contains("attachmentItems"))
        #expect(!raw.contains("Договор.pdf"))
        #expect(!raw.contains("cid-1"))
        let saved = try JSONDecoder().decode([String: NotesIndexEntry].self, from: Data(contentsOf: indexURL))
        #expect(saved["n1"]?.attachments == 2)
        #expect(saved["n1"]?.body == "Текст с вложениями")

        var completed: Bool?
        model.updateNote(id: "n1", title: "С вложениями 2", body: nil) { ok in completed = ok }
        #expect(completed == false)
        #expect(gate.updateCalls == 0)
        #expect(model.notesNote?.title == "С вложениями")
        #expect(model.notesNote?.attachmentItems == items)
        #expect(model.notesNoteNotice?.contains("вложения") == true)
    }

    @Test func indexBodyWithAttachmentsHasNoList() throws {
        let box = folder()
        let indexURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        try FileManager.default.createDirectory(at: indexURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let entries: [String: NotesIndexEntry] = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
                title: "План", created: 1, modified: 500, protected: false,
                body: "Из индекса", attachments: 2
            ),
        ]
        try JSONEncoder().encode(entries).write(to: indexURL)
        let (model, gate) = openNotes(
            folders: [box],
            notes: [note(id: "n1", title: "План", folder: box, modified: 500)],
            indexFile: indexURL
        )
        model.openNote("n1")
        #expect(gate.readCalls == 0)
        #expect(model.notesNote?.attachments == 2)
        #expect(model.notesNote?.attachmentItems.isEmpty == true)
    }

    @Test func notesScriptQueueRunsOperationsOneAtATime() async {
        let runner = RecordingNotesRunner()
        let queue = NotesScriptQueue(runner: runner)
        let results = await withTaskGroup(of: String?.self) { group in
            for index in 0 ..< 4 {
                group.addTask {
                    await queue.run(operation: "op\(index)", arguments: [], input: "{}", timeout: 1)
                }
            }
            var collected: [String?] = []
            for await result in group {
                collected.append(result)
            }
            return collected
        }
        #expect(results.compactMap { $0 }.sorted() == ["op0-ok", "op1-ok", "op2-ok", "op3-ok"])
        #expect(runner.operations.count == 4)
        #expect(runner.peakActive == 1)
    }

    @Test func notesCacheHydratesBeforeLoadAndClearsOnFailure() {
        let cacheURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-cache.json")
        let box = folder()
        let first = AvedoModel.sample()
        first.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        first.notesCacheFileURL = cacheURL
        let seed = FakeNotes()
        seed.folders = [box]
        seed.notes = [note(id: "n1", title: "План", folder: box)]
        first.use(seed)
        first.show(section: .notes)
        #expect(seed.loadCalls == 1)
        #expect(FileManager.default.fileExists(atPath: cacheURL.path))

        let second = AvedoModel.sample()
        second.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        second.notesCacheFileURL = cacheURL
        let deferred = DeferredNotes()
        second.use(deferred)
        second.show(section: .notes)
        guard case .connected(let cached) = second.notesLink else {
            Issue.record("снимок заметок не гидратирован")
            return
        }
        #expect(cached.notes.map(\.id) == ["n1"])
        #expect(second.notesLoading)
        #expect(deferred.loads == 1)

        deferred.finishLoad(NotesPicture(folders: [box], notes: [note(id: "n2", title: "Новая", folder: box)]))
        guard case .connected(let refreshed) = second.notesLink else {
            Issue.record("заметки не обновились")
            return
        }
        #expect(refreshed.notes.map(\.id) == ["n2"])

        let third = AvedoModel.sample()
        third.notesIndexFileURL = testTempURL(prefix: "desk-notes-tests", filename: "notes-index.json")
        third.notesCacheFileURL = cacheURL
        let failing = DeferredNotes()
        third.use(failing)
        third.show(section: .notes)
        #expect(failing.loads == 1)
        failing.finishLoad(nil)
        #expect(third.notesLink == .notConnected)
        #expect(!FileManager.default.fileExists(atPath: cacheURL.path))
    }

    @Test func endToEndNoteCreatesTaskAndOpensBackForEditing() async throws {
        let box = folder()
        let summary = note(id: "n-42", title: "План запуска", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary], section: .notes)
        model.openNote("n-42")
        await waitUntil { model.notesNote?.id == "n-42" }

        model.updateNote(id: "n-42", title: "План запуска — готово", body: "Новый текст")
        await waitUntil {
            gate.updates.contains { $0.id == "n-42" && $0.title == "План запуска — готово" }
        }
        #expect(model.notesNote?.title == "План запуска — готово")
        #expect(model.notesPicture?.notes.first { $0.id == "n-42" }?.title == "План запуска — готово")

        let body = try #require(model.notesNote)
        let taskID = try #require(model.createTask(fromNote: body))
        #expect(model.place.section == .tasks)
        #expect(model.place.cardID == taskID)
        let card = try #require(model.card(taskID))
        #expect(card.title == "План запуска — готово")
        #expect(card.notes.map(\.noteID) == ["n-42"])

        let link = try #require(card.notes.first)
        model.openNoteFromTask(link)
        await waitUntil {
            model.place.section == .notes && model.notesSelectedID == "n-42" && model.notesNote?.id == "n-42"
        }
        #expect(model.notesNote?.title == "План запуска — готово")
        #expect(model.notesNoteNotice == nil)
    }
}

private final class RecordingNotesRunner: NotesScriptRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    private var active = 0
    private var peak = 0

    var operations: [String] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var peakActive: Int {
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    func run(operation: String, arguments: [String], input: String, timeout: TimeInterval) -> String? {
        lock.lock()
        recorded.append(operation)
        active += 1
        peak = max(peak, active)
        lock.unlock()
        Thread.sleep(forTimeInterval: 0.02)
        lock.lock()
        active -= 1
        lock.unlock()
        return "\(operation)-ok"
    }
}

@MainActor
private final class DeferredNotes: NotesStoring {
    private(set) var loads = 0
    private var pending: (@MainActor (NotesPicture?) -> Void)?

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loads += 1
        pending = update
    }

    func finishLoad(_ picture: NotesPicture?) {
        let callback = pending
        pending = nil
        callback?(picture)
    }

    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void) { update(nil) }
    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) { update(nil) }
    func show(id: String, update: @escaping @MainActor (Bool) -> Void) { update(false) }
}
