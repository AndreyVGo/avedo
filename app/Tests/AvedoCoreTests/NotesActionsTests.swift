import Foundation
import Testing
@testable import AvedoCore

@MainActor
private final class FakeActionsNotes: NotesStoring {
    var folders: [AvedoNoteFolder] = []
    var notes: [AvedoNoteSummary] = []
    var bodies: [String: AvedoNoteBody] = [:]
    var failCreate = false
    var failShow = false
    var deferCreate = false
    private(set) var readCalls = 0
    private(set) var createCalls = 0
    private(set) var updateCalls = 0
    private(set) var deleteCalls = 0
    private(set) var moveCalls = 0
    private(set) var showCalls = 0
    private(set) var created: [(title: String, html: String, folderID: String?)] = []
    private(set) var shown: [String] = []
    var nextID = "copy-1"
    private var pendingCreate: (@MainActor (AvedoNoteSummary?) -> Void)?

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void) {
        readCalls += 1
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
        let summary = makeSummary(title: title, folderID: folderID)
        notes.append(summary)
        if deferCreate {
            pendingCreate = update
            return
        }
        update(summary)
    }

    func finishCreate() {
        let callback = pendingCreate
        pendingCreate = nil
        callback?(notes.last(where: { $0.id == nextID }))
    }

    private func makeSummary(title: String, folderID: String?) -> AvedoNoteSummary {
        let folder = folders.first(where: { $0.id == folderID }) ?? folders.first
        let now = 1_800_000_000.0 + Double(notes.count)
        return AvedoNoteSummary(
            id: nextID,
            folderID: folder?.id ?? "",
            account: folder?.account ?? "",
            folderName: folder?.name ?? "",
            title: title,
            created: now,
            modified: now,
            protected: false
        )
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        showCalls += 1
        shown.append(id)
        update(!failShow)
    }

    func update(id: String, title: String, html: String?, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        updateCalls += 1
        update(nil)
    }

    func delete(id: String, update: @escaping @MainActor (Bool) -> Void) {
        deleteCalls += 1
        update(false)
    }

    func move(id: String, folderID: String, update: @escaping @MainActor (AvedoNoteSummary?) -> Void) {
        moveCalls += 1
        update(nil)
    }
}

@MainActor
struct NotesActionsTests {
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
        modified: Double = 500,
        created: Double = 400,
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
        entries: [String: NotesIndexEntry]? = nil
    ) -> (model: AvedoModel, gate: FakeActionsNotes) {
        let model = AvedoModel.sample()
        let indexURL = testTempURL(prefix: "desk-notes-actions-tests", filename: "notes-index.json")
        if let entries {
            try? FileManager.default.createDirectory(
                at: indexURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? JSONEncoder().encode(entries).write(to: indexURL)
        }
        model.notesIndexFileURL = indexURL
        let gate = FakeActionsNotes()
        gate.folders = folders
        gate.notes = notes
        model.use(gate)
        model.show(section: .notes)
        return (model, gate)
    }

    // MARK: - Скопировать текст

    @Test func plainTextCopyUsesLoadedPlaintextWithoutHTMLOrAttachments() {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        let plain = "Первая строка\nВторая строка"
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1",
            title: "План",
            plaintext: plain,
            html: "<div><b>Первая</b></div><div><img src=\"x-apple-data\"></div>",
            attachments: 1,
            summary: summary,
            attachmentItems: [AvedoNoteAttachment(name: "Скан.pdf")]
        )
        model.openNote("n1")
        #expect(model.notePlainTextForCopy("n1") == plain)
        #expect(model.copyNoteText("n1") == plain)
        #expect(model.notesNoteNotice == nil)
    }

    @Test func plainTextCopyFallsBackToIndexBody() {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box, modified: 500)
        let entry = NotesIndexEntry(
            id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "План", created: 400, modified: 500, protected: false,
            body: "Текст из индекса", bodyDate: 501, attachments: 1
        )
        let (model, gate) = openNotes(folders: [box], notes: [summary], entries: ["n1": entry])
        #expect(gate.readCalls == 0)
        #expect(model.notePlainTextForCopy("n1") == "Текст из индекса")
        #expect(model.copyNoteText("n1") == "Текст из индекса")
        #expect(model.notesNoteNotice == nil)
    }

    @Test func plainTextCopyRefusesProtectedEmptyMissingAndUnloaded() {
        let box = folder()
        let lockedSummary = note(id: "p1", title: "Секрет", folder: box, protected: true)
        let (model, gate) = openNotes(folders: [box], notes: [lockedSummary])
        gate.bodies["p1"] = AvedoNoteBody(
            id: "p1", title: "Секрет", plaintext: "Секретное тело",
            html: "<div>Секретное тело</div>", summary: lockedSummary
        )
        model.openNote("p1")
        #expect(model.notePlainTextForCopy("p1") == nil)
        #expect(model.copyNoteText("p1") == nil)
        #expect(model.notesNoteNotice == "Защищённую паролем заметку скопировать нельзя.")
        #expect(model.notesNoteNotice?.contains("Секретное тело") == false)

        let emptySummary = note(id: "e1", title: "Пустая", folder: box, modified: 600)
        let (emptyModel, emptyGate) = openNotes(folders: [box], notes: [emptySummary])
        emptyGate.bodies["e1"] = AvedoNoteBody(
            id: "e1", title: "Пустая", plaintext: "   \n ",
            html: "<div><br></div>", summary: emptySummary
        )
        emptyModel.openNote("e1")
        #expect(emptyModel.notePlainTextForCopy("e1") == nil)
        #expect(emptyModel.copyNoteText("e1") == nil)
        #expect(emptyModel.notesNoteNotice == "Заметка пустая — копировать нечего.")

        let indexEntry = NotesIndexEntry(
            id: "n2", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "Без тела", created: 1, modified: 2, protected: false, body: ""
        )
        let (indexModel, indexGate) = openNotes(folders: [box], notes: [summaryForIndex], entries: ["n2": indexEntry])
        #expect(indexGate.readCalls == 0)
        #expect(indexModel.notePlainTextForCopy("n2") == nil)
        #expect(indexModel.copyNoteText("n2") == nil)
        #expect(indexModel.notesNoteNotice == "Текст заметки ещё не загружен — откройте её.")

        #expect(indexModel.copyNoteText("missing") == nil)
        #expect(indexModel.notesNoteNotice == "Заметка не найдена")
    }

    private var summaryForIndex: AvedoNoteSummary {
        note(id: "n3", title: "Другая", folder: folder(), modified: 700)
    }

    // MARK: - Создать текстовую копию

    @Test func createTextCopyUsesPlainTextSameFolderAndKeepsSource() {
        let box = folder()
        let summary = note(id: "n1", title: "Договор", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        let plain = "Пункт 1\nПункт 2 <без тегов>"
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1",
            title: "Договор",
            plaintext: plain,
            html: "<div><b>Пункт 1</b></div><table><tr><td>Пункт 2</td></tr></table>",
            attachments: 1,
            summary: summary,
            attachmentItems: [AvedoNoteAttachment(name: "Скан.pdf")]
        )
        model.openNote("n1")
        #expect(model.canCreateTextCopy(of: "n1"))

        var completed: AvedoNoteSummary?
        let returned = model.createTextCopy(of: "n1") { completed = $0 }
        #expect(returned?.id == "copy-1")
        #expect(completed?.id == "copy-1")
        #expect(gate.createCalls == 1)
        #expect(gate.created.first?.title == "Договор — копия")
        #expect(gate.created.first?.folderID == "f1")
        #expect(gate.created.first?.html == NotesHTML.html(fromPlain: plain))
        #expect(gate.created.first?.html.contains("<b>") == false)
        #expect(gate.created.first?.html.contains("table") == false)
        #expect(gate.created.first?.html.contains("Скан.pdf") == false)
        #expect(model.notesSelectedID == "copy-1")
        #expect(model.notesNote?.id == "copy-1")
        #expect(model.notesNote?.plaintext == plain)
        #expect(model.notesNoteNotice == "Создана текстовая копия заметки.")

        #expect(gate.updateCalls == 0)
        #expect(gate.deleteCalls == 0)
        #expect(gate.moveCalls == 0)
        #expect(gate.notes.first(where: { $0.id == "n1" })?.title == "Договор")
        #expect(gate.bodies["n1"]?.plaintext == plain)
        #expect(model.notesPicture?.notes.first(where: { $0.id == "n1" })?.title == "Договор")
        #expect(model.notesIndexEntries["n1"]?.body == plain)
        #expect(model.notesPicture?.notes.first(where: { $0.id == "copy-1" })?.folderID == "f1")
        #expect(model.notesIndexEntries["copy-1"]?.body == plain)
    }

    @Test func createTextCopyWorksForFormattingWithoutAttachments() {
        let box = folder()
        let summary = note(id: "n1", title: "План", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1", title: "План", plaintext: "Жирный текст",
            html: "<div><b>Жирный текст</b></div>", attachments: 0, summary: summary
        )
        model.openNote("n1")
        #expect(model.canCreateTextCopy(of: "n1"))
        model.createTextCopy(of: "n1")
        #expect(gate.createCalls == 1)
        #expect(gate.created.first?.html == "<p>Жирный текст</p>")
        #expect(gate.created.first?.folderID == "f1")
        #expect(model.notesNoteNotice == "Создана текстовая копия заметки.")
    }

    @Test func createTextCopyRefusesProtectedEmptyEditableAndUnknown() {
        let box = folder()
        let lockedSummary = note(id: "p1", title: "Секрет", folder: box, protected: true)
        let (model, gate) = openNotes(folders: [box], notes: [lockedSummary])
        gate.bodies["p1"] = AvedoNoteBody(
            id: "p1", title: "Секрет", plaintext: "Секретное тело",
            html: "<div><b>Секретное тело</b></div>", attachments: 1, summary: lockedSummary
        )
        model.openNote("p1")
        #expect(!model.canCreateTextCopy(of: "p1"))
        model.createTextCopy(of: "p1")
        #expect(gate.createCalls == 0)
        #expect(model.notesNoteNotice == "Защищённую паролем заметку скопировать нельзя.")
        #expect(model.notesNoteNotice?.contains("Секретное тело") == false)

        let emptySummary = note(id: "e1", title: "Пустая", folder: box, modified: 600)
        let (emptyModel, emptyGate) = openNotes(folders: [box], notes: [emptySummary])
        emptyGate.bodies["e1"] = AvedoNoteBody(
            id: "e1", title: "Пустая", plaintext: "  \n ",
            html: "<div><b></b></div>", attachments: 1, summary: emptySummary
        )
        emptyModel.openNote("e1")
        #expect(!emptyModel.canCreateTextCopy(of: "e1"))
        emptyModel.createTextCopy(of: "e1")
        #expect(emptyGate.createCalls == 0)
        #expect(emptyModel.notesNoteNotice == "Заметка пустая — копировать нечего.")

        let plainSummary = note(id: "n1", title: "Обычная", folder: box, modified: 700)
        let (plainModel, plainGate) = openNotes(folders: [box], notes: [plainSummary])
        plainGate.bodies["n1"] = AvedoNoteBody(
            id: "n1", title: "Обычная", plaintext: "Простой текст",
            html: "<div>Простой текст</div>", attachments: 0, summary: plainSummary
        )
        plainModel.openNote("n1")
        #expect(!plainModel.canCreateTextCopy(of: "n1"))
        plainModel.createTextCopy(of: "n1")
        #expect(plainGate.createCalls == 0)
        #expect(plainModel.notesNoteNotice == "Текстовая копия доступна только для заметки с вложениями или форматированием.")

        let unknownEntry = NotesIndexEntry(
            id: "u1", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "Не проверено", created: 1, modified: 800, protected: false,
            body: "Текст из индекса", bodyDate: 801
        )
        let unknownSummary = note(id: "u1", title: "Не проверено", folder: box, modified: 800)
        let (unknownModel, unknownGate) = openNotes(
            folders: [box],
            notes: [unknownSummary],
            entries: ["u1": unknownEntry]
        )
        unknownModel.openNote("u1")
        #expect(unknownModel.notesNote?.html == nil)
        #expect(!unknownModel.canCreateTextCopy(of: "u1"))
        unknownModel.createTextCopy(of: "u1")
        #expect(unknownGate.createCalls == 0)
        #expect(unknownModel.notesNoteNotice == NoteEditSafety.unknown.refusalText)
    }

    @Test func createTextCopyFailureShowsNoticeAndKeepsSelection() {
        let box = folder()
        let summary = note(id: "n1", title: "Договор", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1", title: "Договор", plaintext: "Текст",
            html: "<div><b>Текст</b></div>", attachments: 1, summary: summary
        )
        model.openNote("n1")
        gate.failCreate = true
        var completed: AvedoNoteSummary?
        model.createTextCopy(of: "n1") { completed = $0 }
        #expect(completed == nil)
        #expect(gate.createCalls == 1)
        #expect(model.notesNoteNotice == "Не удалось создать копию заметки — попробуйте ещё раз.")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNote?.id == "n1")
        #expect(model.notesPicture?.notes.map(\.id) == ["n1"])
        #expect(gate.notes.count == 1)
    }

    @Test func createTextCopyIgnoresRepeatedClickWhilePending() {
        let box = folder()
        let summary = note(id: "n1", title: "Договор", folder: box)
        let (model, gate) = openNotes(folders: [box], notes: [summary])
        gate.bodies["n1"] = AvedoNoteBody(
            id: "n1", title: "Договор", plaintext: "Текст",
            html: "<div><b>Текст</b></div>", attachments: 1, summary: summary
        )
        model.openNote("n1")
        gate.deferCreate = true
        var first: AvedoNoteSummary?
        model.createTextCopy(of: "n1") { first = $0 }
        #expect(gate.createCalls == 1)
        #expect(model.notesSelectedID == "n1")
        model.createTextCopy(of: "n1")
        #expect(gate.createCalls == 1)
        gate.finishCreate()
        #expect(first?.id == "copy-1")
        #expect(model.notesSelectedID == "copy-1")
        #expect(model.notesNoteNotice == "Создана текстовая копия заметки.")
        // Повтор после завершения снова доступен.
        gate.deferCreate = false
        gate.nextID = "copy-2"
        model.createTextCopy(of: "n1")
        #expect(gate.createCalls == 2)
    }

    @Test func textCopyTitleIsTrimmedBoundedAndNeverEmpty() {
        #expect(AvedoModel.textCopyTitle("  План  ") == "План — копия")
        #expect(AvedoModel.textCopyTitle("   \n ") == "Без названия — копия")
        let long = String(repeating: "а", count: 200)
        let title = AvedoModel.textCopyTitle(long)
        #expect(title.hasSuffix(" — копия"))
        #expect(title.count == 120 + " — копия".count)
        #expect(title.hasPrefix(String(repeating: "а", count: 120)))
    }

    // MARK: - Открыть в Заметках

    @Test func openInNotesKeepsSelectionBodyAndSection() {
        let box = folder()
        let first = note(id: "n1", title: "Первая", folder: box, modified: 100)
        let second = note(id: "n2", title: "Вторая", folder: box, modified: 200)
        let (model, gate) = openNotes(folders: [box], notes: [first, second])
        model.openNote("n1")
        let bodyBefore = model.notesNote
        model.showNoteInApp("n2")
        #expect(gate.shown == ["n2"])
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNote == bodyBefore)
        #expect(model.place.section == .notes)
        #expect(model.notesNoteNotice == nil)

        gate.failShow = true
        model.showNoteInApp("n2")
        #expect(model.notesNoteNotice == "Не удалось открыть заметку в «Заметках».")
        #expect(model.notesSelectedID == "n1")
        #expect(model.notesNote == bodyBefore)
    }
}
