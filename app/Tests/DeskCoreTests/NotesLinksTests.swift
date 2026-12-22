import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class NotesLinksStore: DeskStoring {
    var snapshot: DeskSnapshot
    private(set) var saves = 0
    private(set) var settingsSaves = 0
    var agentWorkingDirectory: String? = nil

    init(_ snapshot: DeskSnapshot = .empty) {
        self.snapshot = snapshot
    }

    func load() throws -> DeskSnapshot { snapshot }

    func save(_ snapshot: DeskSnapshot) throws {
        saves += 1
        self.snapshot = snapshot
    }

    func saveSettings(_ settings: DeskSettings) throws {
        saves += 1
        settingsSaves += 1
        snapshot.settings = settings
    }
}

@MainActor
private final class FakeNotesLinks: NotesStoring {
    var folders: [DeskNoteFolder] = []
    var notes: [DeskNoteSummary] = []
    var bodies: [String: DeskNoteBody] = [:]
    var failLoad = false
    var deferLoad = false
    private var pendingLoad: (@MainActor (NotesPicture?) -> Void)?
    private(set) var loadCalls = 0
    private(set) var readCalls = 0
    private(set) var reads: [String] = []
    private(set) var showCalls = 0
    private(set) var shown: [String] = []

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loadCalls += 1
        if deferLoad {
            pendingLoad = update
            return
        }
        deliver(update)
    }

    private func deliver(_ update: @escaping @MainActor (NotesPicture?) -> Void) {
        if failLoad {
            update(nil)
            return
        }
        update(NotesPicture(folders: folders, notes: notes))
    }

    func finishLoad(picture: NotesPicture? = nil) {
        let callback = pendingLoad
        pendingLoad = nil
        if let picture {
            callback?(picture)
        } else if failLoad {
            callback?(nil)
        } else {
            callback?(NotesPicture(folders: folders, notes: notes))
        }
    }

    func read(id: String, update: @escaping @MainActor (DeskNoteBody?) -> Void) {
        readCalls += 1
        reads.append(id)
        if let body = bodies[id] {
            update(body)
            return
        }
        if let note = notes.first(where: { $0.id == id }) {
            update(DeskNoteBody(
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

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        update(nil)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        showCalls += 1
        shown.append(id)
        update(true)
    }
}

@MainActor
struct NotesLinksTests {
    private func temporaryIndexURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-notes-links-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("notes-index.json")
    }

    private func makeModel(
        cards: [WorkCard] = [],
        section: Section = .tasks
    ) -> (model: DeskModel, store: NotesLinksStore) {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards
        snapshot.settings.place = Place(section: section, taskLayout: .board, cardID: nil)
        let store = NotesLinksStore(snapshot)
        let model = DeskModel(snapshot: snapshot, store: store)
        model.notesIndexFileURL = temporaryIndexURL()
        return (model, store)
    }

    private func card(
        _ id: String = "T-1",
        notes: [TaskNoteLink] = [],
        letters: [TaskLetterLink] = [],
        mail: [TaskMail] = []
    ) -> WorkCard {
        WorkCard(id: id, title: "Задача", column: .new, quadrant: 1, mail: mail, letters: letters, notes: notes)
    }

    private func summary(
        id: String,
        title: String,
        folderName: String = "Заметки",
        modified: Double = 100
    ) -> DeskNoteSummary {
        DeskNoteSummary(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: folderName,
            title: title,
            created: 10,
            modified: modified
        )
    }

    private func entry(
        id: String,
        title: String,
        folderName: String = "Заметки",
        modified: Double = 100,
        body: String = ""
    ) -> NotesIndexEntry {
        NotesIndexEntry(
            id: id,
            folderID: "f1",
            account: "iCloud",
            folderName: folderName,
            title: title,
            created: 10,
            modified: modified,
            protected: false,
            body: body,
            bodyDate: nil,
            attachments: 0
        )
    }

    private func waitFor(_ condition: @escaping @MainActor () -> Bool) async -> Bool {
        for _ in 0 ..< 200 {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
        return condition()
    }

    // MARK: - Привязка, дедуп, отвязка

    @Test func bindDeduplicatesPersistsAndUnbindKeepsTask() throws {
        let (model, store) = makeModel(cards: [card(
            letters: [TaskLetterLink(rfcID: "doc@host", subject: "Договор")],
            mail: [TaskMail(id: "D-4", title: "Договор")]
        )])

        #expect(model.bindNote("T-1", noteID: "n/1", title: "  План  "))
        #expect(model.cards[0].notes == [TaskNoteLink(noteID: "n/1", title: "План")])
        #expect(store.snapshot.cards[0].notes == [TaskNoteLink(noteID: "n/1", title: "План")])

        let savesAfterFirst = store.saves
        #expect(model.bindNote("T-1", noteID: "n/1", title: "Другое имя"))
        #expect(model.cards[0].notes.count == 1)
        #expect(model.cards[0].notes[0].title == "План")
        #expect(store.saves == savesAfterFirst)

        #expect(!model.bindNote("T-1", noteID: "   ", title: "Пусто"))
        #expect(!model.bindNoteLink("нет-такой", link: TaskNoteLink(noteID: "n2", title: "Нет")))
        #expect(model.cards[0].notes.count == 1)

        let reopened = DeskModel(snapshot: store.snapshot, store: store)
        reopened.notesIndexFileURL = temporaryIndexURL()
        #expect(reopened.cards[0].notes == [TaskNoteLink(noteID: "n/1", title: "План")])
        #expect(reopened.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(reopened.cards[0].letters == [TaskLetterLink(rfcID: "doc@host", subject: "Договор")])

        model.unbindNote("T-1", noteID: "n/1")
        #expect(model.cards[0].notes.isEmpty)
        #expect(model.card("T-1") != nil)
        #expect(model.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(model.cards[0].letters.count == 1)
        #expect(store.snapshot.cards[0].notes.isEmpty)
    }

    @Test func bindNoteAcceptsBodySummaryAndFillsTitleFromIndex() throws {
        let (model, _) = makeModel(cards: [card()])

        let body = DeskNoteBody(id: "n1", title: "  План работ  ", plaintext: "Текст")
        #expect(model.bindNote("T-1", note: body))
        #expect(model.cards[0].notes == [TaskNoteLink(noteID: "n1", title: "План работ")])

        #expect(model.bindNote("T-1", summary: summary(id: "n2", title: "Отчёт")))
        #expect(model.cards[0].notes.last == TaskNoteLink(noteID: "n2", title: "Отчёт"))

        model.notesIndexEntries["n3"] = entry(id: "n3", title: "Из индекса")
        #expect(model.bindNoteLink("T-1", link: TaskNoteLink(noteID: "n3", title: "  ")))
        #expect(model.cards[0].notes.last == TaskNoteLink(noteID: "n3", title: "Из индекса"))

        #expect(model.bindNoteLink("T-1", link: TaskNoteLink(noteID: "n4", title: "")))
        #expect(model.cards[0].notes.last == TaskNoteLink(noteID: "n4", title: ""))
        #expect(model.cards[0].notes.count == 4)
    }

    // MARK: - Задача из заметки

    @Test func createTaskFromNoteUsesTitleOrFirstLineAndKeepsRates() throws {
        let (model, store) = makeModel()
        let titled = DeskNoteBody(id: "note/1", title: "  Договор на подпись  ", plaintext: "Текст заметки")
        let first = try #require(model.createTask(fromNote: titled))
        let card = try #require(model.card(first))
        #expect(card.title == "Договор на подпись")
        #expect(card.column == .new)
        #expect(card.quadrant == 4)
        #expect(card.notes == [TaskNoteLink(noteID: "note/1", title: "Договор на подпись")])
        #expect(card.letters.isEmpty)
        #expect(card.mail.isEmpty)
        #expect(model.place.section == .tasks)
        #expect(model.place.taskLayout == .board)
        #expect(model.place.cardID == first)
        #expect(model.taskWindowID == first)
        #expect(model.hours.isEmpty)
        #expect(model.clientRate.isEmpty)
        #expect(model.internalRate.isEmpty)
        #expect(store.snapshot.cards.map(\.id) == [first])

        let untitled = DeskNoteBody(id: "note/2", title: "   ", plaintext: "\n\n  Первая строка  \nВторая строка")
        let second = try #require(model.createTask(fromNote: untitled))
        let secondCard = try #require(model.card(second))
        #expect(secondCard.title == "Первая строка")
        #expect(secondCard.notes == [TaskNoteLink(noteID: "note/2", title: "Первая строка")])

        let noTitleNoBody = DeskNoteBody(id: "note/3", title: "", plaintext: " \n\t ")
        let before = model.cards
        #expect(model.createTask(fromNote: noTitleNoBody) == nil)
        #expect(model.createTask(fromNote: DeskNoteBody(id: "  ", title: "Есть", plaintext: "Текст")) == nil)
        #expect(model.cards == before)
        #expect(model.taskWindowID == second)
    }

    // MARK: - Связанные задачи и предикаты

    @Test func linkedCardsIgnoreLegacyMailAndLetters() throws {
        let noteLink = TaskNoteLink(noteID: "n1", title: "План")
        let letterLink = TaskLetterLink(rfcID: "doc@host", subject: "Договор")
        let (model, _) = makeModel(cards: [
            card("T-1", notes: [noteLink, noteLink]),
            card("T-2", letters: [letterLink]),
            card("T-3", mail: [TaskMail(id: "n1", title: "План")]),
        ])

        #expect(model.linkedCards(for: "n1").map(\.id) == ["T-1"])
        #expect(model.linkedCards(for: noteLink).map(\.id) == ["T-1"])
        #expect(model.linkedNoteIDs() == ["n1"])
        #expect(model.isNoteLinked(noteID: "n1"))
        #expect(model.isNoteLinked(noteLink))
        #expect(!model.isNoteLinked(noteID: "n2"))
        #expect(model.linkedCards(for: "n2").isEmpty)

        let (letterModel, _) = makeModel(cards: [
            card("T-1", notes: [noteLink]),
            card("T-2", letters: [letterLink]),
        ])
        #expect(letterModel.linkedCards(for: letterLink).map(\.id) == ["T-2"])
    }

    // MARK: - Пикер по локальному индексу

    @Test func notesForPickerUsesOnlyLocalIndexAndPicture() throws {
        let (model, _) = makeModel()
        let gate = FakeNotesLinks()
        gate.folders = [DeskNoteFolder(id: "f1", account: "iCloud", name: "Заметки")]
        gate.notes = [summary(id: "p1", title: "Из списка", folderName: "Работа", modified: 10)]
        model.use(gate)
        model.notesLink = .connected(NotesPicture(
            folders: gate.folders,
            notes: [summary(id: "p1", title: "Из списка", folderName: "Работа", modified: 10)]
        ))
        model.notesIndexEntries["p1"] = entry(id: "p1", title: "Из индекса", modified: 999, body: "старое тело")
        model.notesIndexEntries["n2"] = entry(
            id: "n2",
            title: "Альфа",
            folderName: "Проекты",
            modified: 200,
            body: "про договор"
        )
        model.notesIndexEntries["n3"] = entry(
            id: "n3",
            title: "Бета",
            folderName: "Дом",
            modified: 300,
            body: "купить молоко"
        )

        let all = model.notesForPicker(query: "")
        #expect(all.map(\.noteID) == ["n3", "n2", "p1"])
        #expect(all.map(\.title) == ["Бета", "Альфа", "Из списка"])
        #expect(model.notesForPicker(query: "  АЛЬФА ").map(\.noteID) == ["n2"])
        #expect(model.notesForPicker(query: "проекты").map(\.noteID) == ["n2"])
        #expect(model.notesForPicker(query: "молоко").map(\.noteID) == ["n3"])
        #expect(model.notesForPicker(query: "спис").map(\.noteID) == ["p1"])
        #expect(model.notesForPicker(query: "не найдено").isEmpty)
        #expect(gate.loadCalls == 0)
        #expect(gate.readCalls == 0)
    }

    // MARK: - Открытие заметки из задачи

    @Test func openNoteFromTaskSwitchesSectionAndOpensFromIndex() throws {
        let link = TaskNoteLink(noteID: "n1", title: "План")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])
        let gate = FakeNotesLinks()
        gate.folders = [DeskNoteFolder(id: "f1", account: "iCloud", name: "Заметки")]
        gate.notes = [summary(id: "n1", title: "План", modified: 100)]
        model.use(gate)
        model.notesIndexEntries["n1"] = entry(id: "n1", title: "План", modified: 100, body: "Текст из индекса")

        // Открытие задачи и показ раздела задач заметки не читают.
        model.open("T-1")
        model.show(section: .tasks)
        model.show(section: .today)
        #expect(gate.loadCalls == 0)
        #expect(gate.readCalls == 0)

        model.openNoteFromTask(link)
        #expect(model.place.section == .notes)
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNote?.plaintext == "Текст из индекса")
        #expect(model.notesNoteLoading == false)
        #expect(model.taskNoteNotice == nil)
        #expect(gate.loadCalls == 1)
        #expect(gate.readCalls == 0)
        #expect(model.cards[0].notes == [link])
    }

    @Test func openNoteFromTaskOpensNoteFromLoadedList() throws {
        let link = TaskNoteLink(noteID: "n2", title: "Отчёт")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])
        let gate = FakeNotesLinks()
        gate.folders = [DeskNoteFolder(id: "f1", account: "iCloud", name: "Заметки")]
        gate.notes = [summary(id: "n2", title: "Отчёт")]
        model.use(gate)

        model.openNoteFromTask(link)
        #expect(model.place.section == .notes)
        #expect(model.notesSelectedID == "n2")
        #expect(model.notesNote?.title == "Отчёт")
        #expect(model.notesNote?.plaintext == "Текст «Отчёт»")
        #expect(model.taskNoteNotice == nil)
        #expect(gate.loadCalls == 1)
        #expect(gate.readCalls == 1)
        #expect(gate.reads == ["n2"])
        #expect(model.cards[0].notes == [link])
    }

    @Test func openNoteFromTaskMissingNoteShowsNoticeAndKeepsLink() throws {
        let link = TaskNoteLink(noteID: "n9", title: "Пропала")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])
        let gate = FakeNotesLinks()
        gate.notes = [summary(id: "n1", title: "Другая")]
        model.use(gate)

        model.openNoteFromTask(link)
        #expect(model.place.section == .notes)
        #expect(model.taskNoteNotice == "Заметка не найдена")
        #expect(model.notesSelectedID == nil)
        #expect(model.cards[0].notes == [link])
        #expect(gate.loadCalls == 1)
        #expect(gate.readCalls == 0)
    }

    @Test func openNoteFromTaskWithoutStoreShowsNoticeAndKeepsLink() throws {
        let link = TaskNoteLink(noteID: "n1", title: "План")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])

        model.openNoteFromTask(link)
        #expect(model.taskNoteNotice == "Заметки не подключены")
        #expect(model.place.section == .tasks)
        #expect(model.cards[0].notes == [link])
        #expect(model.notesSelectedID == nil)

        let gate = FakeNotesLinks()
        model.use(gate)
        model.openNoteFromTask(TaskNoteLink(noteID: "  ", title: "Пусто"))
        #expect(model.taskNoteNotice == "Заметка не найдена")
        #expect(gate.loadCalls == 0)
        #expect(gate.readCalls == 0)
        #expect(model.place.section == .tasks)
    }

    @Test func openNoteFromTaskWaitsForAsyncListLoad() async throws {
        let link = TaskNoteLink(noteID: "n1", title: "План")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])
        let gate = FakeNotesLinks()
        gate.deferLoad = true
        gate.notes = [summary(id: "n1", title: "План")]
        model.use(gate)

        model.openNoteFromTask(link)
        #expect(model.place.section == .notes)
        #expect(model.taskNoteNotice == nil)
        #expect(model.notesSelectedID == nil)
        #expect(model.notesLoading)
        #expect(gate.loadCalls == 1)

        gate.finishLoad()
        let opened = await waitFor { model.notesSelectedID == "n1" && model.notesNote != nil }
        #expect(opened)
        #expect(model.taskNoteNotice == nil)
        #expect(model.notesNote?.plaintext == "Текст «План»")
        #expect(gate.loadCalls == 1)
        #expect(gate.readCalls == 1)
        #expect(model.cards[0].notes == [link])
    }

    @Test func openNoteFromTaskAsyncMissingNoteShowsNotice() async throws {
        let link = TaskNoteLink(noteID: "n9", title: "Пропала")
        let (model, _) = makeModel(cards: [card("T-1", notes: [link])])
        let gate = FakeNotesLinks()
        gate.deferLoad = true
        gate.notes = [summary(id: "n1", title: "Другая")]
        model.use(gate)

        model.openNoteFromTask(link)
        #expect(model.taskNoteNotice == nil)
        gate.finishLoad()
        let noticed = await waitFor { model.taskNoteNotice == "Заметка не найдена" }
        #expect(noticed)
        #expect(model.cards[0].notes == [link])
        #expect(model.notesSelectedID == nil)
        #expect(gate.readCalls == 0)
    }
}
