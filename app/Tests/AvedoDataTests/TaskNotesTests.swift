import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct TaskNotesTests {
    private func makeCard(notes: [TaskNoteLink] = [], letters: [TaskLetterLink] = [], mail: [TaskMail] = []) -> WorkCard {
        WorkCard(
            id: "A-1",
            title: "Задача со ссылками на заметки",
            column: .new,
            quadrant: 1,
            mail: mail,
            letters: letters,
            notes: notes
        )
    }

    @Test func notesRoundTripThroughStoreWithSpecialCharacters() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tricky = TaskNoteLink(noteID: "Заметка: A/B @ 2026", title: "Счёт \"Ромашка\" / январь")
        let slash = TaskNoteLink(noteID: "x-coredata://CD-Note/p1", title: "План")
        let quiet = TaskNoteLink(noteID: "note @ 1/2:3")
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [makeCard(notes: [tricky, slash, quiet])]
        let store = FileAvedoStore(directory: folder)
        try store.save(snapshot)

        let text = try String(contentsOf: folder.appendingPathComponent("tasks/A-1.md"), encoding: .utf8)
        #expect(text.contains("notes:\n"))
        #expect(text.contains("x-coredata%3A%2F%2FCD-Note%2Fp1 План"))
        #expect(!text.contains("letters:"))
        #expect(!text.contains("mail:"))
        let headerLines = text.components(separatedBy: "\n").dropFirst().prefix { $0 != "---" }
        let keys = headerLines
            .filter { !$0.hasPrefix("  - ") }
            .map { String($0.split(separator: ":", maxSplits: 1)[0]) }
        #expect(Array(keys) == ["id", "order", "column", "quadrant", "notes"])
        #expect(!text.contains("plaintext"))
        #expect(!text.contains("attachments"))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.count == 1)
        #expect(loaded.cards[0].notes == [tricky, slash, quiet])
        #expect(loaded.cards[0].notes.map(\.id) == [tricky.noteID, slash.noteID, quiet.noteID])
        #expect(loaded.cards[0].notes[2].line == quiet.noteID)
        #expect(loaded.cards[0].notes[2].title == "")
        #expect(loaded.cards[0].mail.isEmpty)
        #expect(loaded.cards[0].letters.isEmpty)

        // Повторное сохранение даёт те же байты.
        let before = try Data(contentsOf: folder.appendingPathComponent("tasks/A-1.md"))
        try FileAvedoStore(directory: folder).save(loaded)
        let after = try Data(contentsOf: folder.appendingPathComponent("tasks/A-1.md"))
        #expect(before == after)
    }

    @Test func duplicatesByNoteIDKeepFirstAndBadLinesAreSkipped() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "notes:\n"
                + "  - \"note-1 Первая\"\n"
                + "  - \"note-1 Вторая\"\n"
                + "  - \"note%2F2 Вторая заметка\"\n"
                + "  - \"\"\n"
                + "  - \"   \"\n"
                + "  - \"%ZZ Битый ключ\"\n"
                + "  - \"%20 Пробел\"\n"
                + "  - \"note%403\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        let notes = loaded.cards[0].notes
        #expect(notes.count == 3)
        #expect(notes[0] == TaskNoteLink(noteID: "note-1", title: "Первая"))
        #expect(notes[1] == TaskNoteLink(noteID: "note/2", title: "Вторая заметка"))
        #expect(notes[2] == TaskNoteLink(noteID: "note@3", title: ""))
    }

    @Test func aScalarNotesFieldRejectsTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "notes: \"note-1 Заголовок\"\n")
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("ссылки на заметки должны быть списком") == true)
    }

    @Test func oldTaskFileWithoutNotesReadsWithEmptyLinks() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.count == 1)
        #expect(loaded.cards[0].notes.isEmpty)
        #expect(loaded.cards[0].mail.isEmpty)
        #expect(loaded.cards[0].letters.isEmpty)
    }

    @Test func mailLettersAndNotesCoexistWithoutMixing() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "mail:\n  - \"D-4 Договор\"\n"
                + "letters:\n  - \"rfc%3AA%40B Тема письма\"\n"
                + "notes:\n  - \"note%2F1 План встречи\"\n  - \"note%3A2\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        let card = try #require(loaded.cards.first)
        #expect(card.mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(card.letters == [TaskLetterLink(rfcID: "A@B", subject: "Тема письма")])
        #expect(card.notes == [
            TaskNoteLink(noteID: "note/1", title: "План встречи"),
            TaskNoteLink(noteID: "note:2"),
        ])
        #expect(!card.notes.contains { $0.noteID == "D-4" })

        try FileAvedoStore(directory: folder).save(loaded)
        let after = try Data(contentsOf: folder.appendingPathComponent("tasks/T-9.md"))
        try FileAvedoStore(directory: folder).save(try FileAvedoStore(directory: folder).load())
        let again = try Data(contentsOf: folder.appendingPathComponent("tasks/T-9.md"))
        #expect(after == again)
    }

    @Test func legacyFileWithoutNotesKeepsExactBytes() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "mail:\n  - \"D-4 Договор\"\nletters:\n  - \"rfc%3AA%40B Тема\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        try FileAvedoStore(directory: folder).save(loaded)
        let saved = try String(contentsOf: folder.appendingPathComponent("tasks/T-9.md"), encoding: .utf8)
        let expected = """
        ---
        id: T-9
        order: 0
        column: new
        quadrant: 1
        mail:
          - "D-4 Договор"
        letters:
          - "rfc%3AA%40B Тема"
        ---

        Временная

        """
        #expect(saved == expected)
        #expect(!saved.contains("notes:"))
    }

    @Test func bindAndUnbindNotesSurviveFileReopen() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.bindNote("T-9", noteID: "note/1", title: "План"))
        #expect(model.bindNote("T-9", noteID: "note/1", title: "План"))
        #expect(model.card("T-9")?.notes == [TaskNoteLink(noteID: "note/1", title: "План")])

        var again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card("T-9")?.notes == [TaskNoteLink(noteID: "note/1", title: "План")])

        again.unbindNote("T-9", noteID: "note/1")
        let third = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(third.card("T-9")?.notes.isEmpty == true)
        #expect(third.card("T-9")?.title == "Временная")
    }

    @Test func taskFromNoteWritesOnlyKeyAndTitleNotBody() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        let body = "ТЕЛО-ЗАМЕТКИ-НЕ-В-ФАЙЛЕ"
        let note = AvedoNoteBody(id: "note @ 1/2", title: "Разобрать договор", plaintext: body)
        let id = try #require(model.createTask(fromNote: note))
        let file = try String(contentsOf: folder.appendingPathComponent("tasks/\(id).md"), encoding: .utf8)
        #expect(file.contains("notes:"))
        #expect(file.contains("note%20%40%201%2F2 Разобрать договор"))
        #expect(file.contains("Разобрать договор"))
        #expect(!file.contains(body))

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.card(id)?.notes == [TaskNoteLink(noteID: "note @ 1/2", title: "Разобрать договор")])
    }
}
