import Testing
@testable import AvedoCore

struct NoteEditSafetyTests {
    private func classify(_ html: String?, attachments: Int = 0, protected: Bool = false) -> NoteEditSafety {
        NoteEditSafety.classify(html: html, attachments: attachments, protected: protected)
    }

    @Test func plainContainersStayEditable() {
        #expect(classify("<div>Заголовок</div><div>Текст</div>") == .editable)
        #expect(classify("<p>Строка</p><p><br></p><span>ещё</span>") == .editable)
        #expect(classify("<DIV><BR></DIV>") == .editable)
        #expect(classify("<div><br/></div>") == .editable)
        #expect(classify("") == .editable)
        #expect(classify("<!-- служебный комментарий --><div>Текст</div>") == .editable)
        #expect(classify("Просто текст без разметки") == .editable)
    }

    @Test func attachmentsProtectTheNote() {
        #expect(classify("<div>Текст</div>", attachments: 1) == .protected(.attachments))
        #expect(classify(nil, attachments: 2) == .protected(.attachments))
    }

    @Test func passwordProtectsTheNote() {
        #expect(classify("<div>Текст</div>", protected: true) == .locked)
        #expect(classify(nil, attachments: 1, protected: true) == .locked)
    }

    @Test func missingHTMLIsUnknown() {
        #expect(classify(nil) == .unknown)
        #expect(classify(nil, attachments: 0, protected: false).allowsEditingAttempt)
        #expect(!classify(nil).canEdit)
    }

    @Test func formattingProtectsTheNote() {
        let cases = [
            "<div><img src=\"x-apple-data\"></div>",
            "<div><object type=\"public.jpeg\"></object></div>",
            "<table><tr><td>1</td></tr></table>",
            "<ul><li>Пункт</li></ul>",
            "<div><a href=\"applenote://note\">Ссылка</a></div>",
            "<div><span style=\"font-weight:bold\">Жирный</span></div>",
            "<h2>Подзаголовок</h2>",
            "<div><b>Жирный</b></div>",
            "<div><i>Курсив</i></div>",
            "<div><u>Подчёркнутый</u></div>",
            "<div><strike>Зачёркнутый</strike></div>",
            "<div><font face=\"Helvetica\">Текст</font></div>",
            "<div class=\"Apple-checklist\"><br></div>",
            "<div><br",
        ]
        for html in cases {
            #expect(
                classify(html) == .protected(.formatting),
                "ожидалось форматирование: \(html)"
            )
        }
    }

    @Test func titleHeadingDoesNotProtectPlainNote() {
        #expect(
            NoteEditSafety.classify(
                html: "<h1>План</h1>\n<div>Текст</div>",
                attachments: 0, protected: false, title: "План"
            ) == .editable
        )
        #expect(
            NoteEditSafety.classify(
                html: "<h1>План</h1>\n<div><b>Текст</b></div>",
                attachments: 0, protected: false, title: "План"
            ) == .protected(.formatting)
        )
        #expect(
            NoteEditSafety.classify(
                html: "<h1>Другой заголовок</h1>\n<div>Текст</div>",
                attachments: 0, protected: false, title: "План"
            ) == .protected(.formatting)
        )
        #expect(
            NoteEditSafety.classify(
                html: "<div>Текст</div>\n<h1>План</h1>",
                attachments: 0, protected: false, title: "План"
            ) == .protected(.formatting)
        )
    }

    @Test func refusalTextsAreSpecific() {
        #expect(NoteEditSafety.editable.refusalText == nil)
        #expect(NoteEditSafety.locked.refusalText?.contains("парол") == true)
        #expect(NoteEditSafety.protected(.attachments).refusalText?.contains("вложения") == true)
        #expect(NoteEditSafety.protected(.formatting).refusalText?.contains("форматирование") == true)
        #expect(NoteEditSafety.unknown.refusalText?.contains("не проверено") == true)
        #expect(NoteEditSafety.protected(.attachments).isReadOnly)
        #expect(NoteEditSafety.unknown.allowsEditingAttempt)
        #expect(!NoteEditSafety.protected(.formatting).allowsEditingAttempt)
    }

    @Test func inspectUsesBodyEntryAndSummary() {
        let summary = AvedoNoteSummary(
            id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "План", created: 1, modified: 2, protected: false
        )
        let entry = NotesIndexEntry(
            id: "n1", folderID: "f1", account: "iCloud", folderName: "Заметки",
            title: "План", created: 1, modified: 2, body: "Текст", attachments: 3
        )
        #expect(NoteEditSafety.inspect(body: nil, entry: entry, summary: summary) == .protected(.attachments))

        let body = AvedoNoteBody(
            id: "n1", title: "План", plaintext: "Текст",
            html: "<div><b>Текст</b></div>", attachments: 0, summary: summary
        )
        #expect(NoteEditSafety.inspect(body: body, entry: nil, summary: summary) == .protected(.formatting))

        let plain = AvedoNoteBody(
            id: "n1", title: "План", plaintext: "Текст",
            html: "<div>Текст</div>", attachments: 0, summary: summary
        )
        #expect(NoteEditSafety.inspect(body: plain, entry: nil, summary: summary) == .editable)

        let emptyHTMLWithText = AvedoNoteBody(
            id: "n1", title: "План", plaintext: "Текст",
            html: "  ", attachments: 0, summary: summary
        )
        #expect(NoteEditSafety.inspect(body: emptyHTMLWithText, entry: nil, summary: summary) == .unknown)
    }
}
