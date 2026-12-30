import AvedoCore
import AvedoData
import Foundation
import Testing

@MainActor
struct MailLinksTests {
    @Test func linkKeyFormatsAndIdentity() throws {
        let rfc = TaskLetterLink(rfcID: " <ABC@Mail.Example> ", subject: " Тема письма ")
        #expect(rfc.rfcID == "ABC@Mail.Example")
        #expect(rfc.linkKey == "rfc:ABC@Mail.Example")
        #expect(rfc.id == rfc.linkKey)
        #expect(rfc.line == "Тема письма")

        let quiet = TaskLetterLink(rfcID: "ABC@Mail.Example")
        #expect(quiet.line == quiet.linkKey)
        #expect(quiet.id == "rfc:ABC@Mail.Example")

        let app = TaskLetterLink(
            account: "a|b c",
            mailbox: "Входящие/2026",
            appID: "id:1%2",
            subject: "Договор"
        )
        #expect(app.linkKey == "app:a%7Cb%20c|%D0%92%D1%85%D0%BE%D0%B4%D1%8F%D1%89%D0%B8%D0%B5%2F2026|id%3A1%252")
        #expect(app.linkKey.split(separator: "|", omittingEmptySubsequences: false).count == 3)
        #expect(app.id == app.linkKey)
        #expect(app.line == "Договор")
    }

    @Test func linkKeyPercentEncodingRoundTripsAnyText() throws {
        let samples = [
            "привет мир",
            "a/b \"кавычки\" \\ слэш",
            "|%7C 100%",
            "😀 emoji",
            "",
        ]
        for sample in samples {
            let encoded = MailLinkKey.encode(sample)
            #expect(encoded.unicodeScalars.allSatisfy { $0.isASCII })
            #expect(MailLinkKey.decode(encoded) == sample)
        }
        #expect(MailLinkKey.encode("я") == "%D1%8F")
        #expect(MailLinkKey.encode("a|b") == "a%7Cb")
        #expect(MailLinkKey.decode("%D1%8F") == "я")
        #expect(MailLinkKey.decode("%ZZ") == nil)
        #expect(MailLinkKey.decode("плохой") == "плохой")
    }

    @Test func restoreFromKeyRoundTrips() throws {
        let rfc = TaskLetterLink(rfcID: "ABC@Mail.Example", subject: "Тема")
        #expect(TaskLetterLink(key: rfc.linkKey, subject: rfc.subject) == rfc)

        let app = TaskLetterLink(
            account: "acc | 1",
            mailbox: "Входящие/2026",
            appID: "id:1%2 \"x\"",
            subject: "Тема / с слэшем"
        )
        let restored = TaskLetterLink(key: app.linkKey, subject: app.subject)
        #expect(restored == app)
        #expect(restored.linkKey == app.linkKey)

        // В файле ключ закодирован целиком; декодируем так же, как парсер.
        let storageKey = try #require(MailLinkKey.decode(MailLinkKey.encode(app.linkKey)))
        let fromStorage = TaskLetterLink(key: storageKey, subject: app.subject)
        #expect(fromStorage == app)
        #expect(fromStorage.linkKey == app.linkKey)
    }

    @Test func brokenKeysLeaveFieldsEmpty() throws {
        for key in ["", "junk", "rfc:", "rfc:   ", "app:", "app:a|b", "app:a|b|c|d", "app:a|b|", "app:%ZZ|b|c"] {
            #expect(MailLinkKey.parse(key) == nil)
            let link = TaskLetterLink(key: key, subject: "Тема")
            #expect(link.rfcID == nil)
            #expect(link.account == "")
            #expect(link.mailbox == "")
            #expect(link.appID == "")
            #expect(link.subject == "Тема")
        }
    }

    @Test func lettersRoundTripThroughStore() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let rfc = TaskLetterLink(rfcID: "ABC@Mail.Example", subject: "Договор")
        let cyrillic = TaskLetterLink(
            account: "Рабочая почта",
            mailbox: "Входящие/2026",
            appID: "id: 1/2",
            subject: "Счёт \"Ромашка\" / январь"
        )
        let quiet = TaskLetterLink(account: "acc", mailbox: "box", appID: "app-1")
        var snapshot = AvedoSnapshot.empty
        snapshot.cards = [
            WorkCard(
                id: "A-1",
                title: "Задача со ссылками",
                column: .new,
                quadrant: 1,
                letters: [rfc, cyrillic, quiet]
            ),
        ]
        let store = FileAvedoStore(directory: folder)
        try store.save(snapshot)

        let text = try String(contentsOf: folder.appendingPathComponent("tasks/A-1.md"), encoding: .utf8)
        #expect(text.contains("letters:\n"))
        #expect(text.contains("  - \"rfc%3AABC%40Mail.Example Договор\"\n"))
        #expect(!text.contains("mail:"))
        // В файле только ключ и тема: нет полей отправителя, даты и тела.
        let headerLines = text.components(separatedBy: "\n").dropFirst().prefix { $0 != "---" }
        let keys = headerLines
            .filter { !$0.hasPrefix("  - ") }
            .map { String($0.split(separator: ":", maxSplits: 1)[0]) }
        #expect(Array(keys) == ["id", "order", "column", "quadrant", "letters"])
        #expect(!text.contains("От:"))
        #expect(!text.contains("from:"))
        #expect(!text.contains("date:"))
        #expect(!text.contains("body:"))

        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.count == 1)
        #expect(loaded.cards[0].letters == [rfc, cyrillic, quiet])
        #expect(loaded.cards[0].letters.map(\.linkKey) == [rfc.linkKey, cyrillic.linkKey, quiet.linkKey])
        #expect(loaded.cards[0].letters[2].line == quiet.linkKey)
        #expect(loaded.cards[0].mail.isEmpty)

        // Повторное сохранение даёт те же байты.
        let before = try Data(contentsOf: folder.appendingPathComponent("tasks/A-1.md"))
        try FileAvedoStore(directory: folder).save(loaded)
        let after = try Data(contentsOf: folder.appendingPathComponent("tasks/A-1.md"))
        #expect(before == after)
    }

    @Test func legacyMailOnlyFileKeepsExactBytes() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "mail:\n  - \"D-4 Договор\"\n")
        let file = folder.appendingPathComponent("tasks/T-9.md")
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards[0].mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(loaded.cards[0].letters.isEmpty)
        try FileAvedoStore(directory: folder).save(loaded)
        let saved = try String(contentsOf: file, encoding: .utf8)
        let expected = """
        ---
        id: T-9
        order: 0
        column: new
        quadrant: 1
        mail:
          - "D-4 Договор"
        ---

        Временная

        """
        #expect(saved == expected)
        #expect(!saved.contains("letters:"))
    }

    @Test func oldTaskFileWithoutLettersReadsWithEmptyLinks() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder)
        let loaded = try FileAvedoStore(directory: folder).load()
        #expect(loaded.cards.count == 1)
        #expect(loaded.cards[0].letters.isEmpty)
        #expect(loaded.cards[0].mail.isEmpty)
    }

    @Test func legacyMailAndLettersDoNotMix() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "mail:\n  - \"D-4 Договор\"\nletters:\n  - \"rfc%3AA%40B Тема письма\"\n  - \"app%3Aacc%7Cbox%7Cid\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        let card = try #require(loaded.cards.first)
        #expect(card.mail == [TaskMail(id: "D-4", title: "Договор")])
        #expect(card.letters == [
            TaskLetterLink(rfcID: "A@B", subject: "Тема письма"),
            TaskLetterLink(account: "acc", mailbox: "box", appID: "id"),
        ])
        #expect(card.letters[1].line == card.letters[1].linkKey)
        #expect(!card.letters.contains { $0.linkKey == "D-4" })
    }

    @Test func duplicatesByLinkKeyKeepFirstAndBadTokensAreSkipped() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(
            to: folder,
            header: "letters:\n"
                + "  - \"rfc%3AA%40B Первая\"\n"
                + "  - \"rfc%3AA%40B Вторая\"\n"
                + "  - \"rfc%3A%3CA%40B%3E Третья\"\n"
                + "  - \"not-a-key Тема\"\n"
                + "  - \"%20 Тема\"\n"
                + "  - \"\"\n"
                + "  - \"app%3Aacc%7Cbox%7Cid\"\n"
        )
        let loaded = try FileAvedoStore(directory: folder).load()
        let letters = loaded.cards[0].letters
        #expect(letters.count == 2)
        #expect(letters[0] == TaskLetterLink(rfcID: "A@B", subject: "Первая"))
        #expect(letters[1] == TaskLetterLink(account: "acc", mailbox: "box", appID: "id"))
        #expect(letters[1].subject == "")
    }

    @Test func aScalarLettersFieldRejectsTheFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeAvedo(to: folder, header: "letters: \"rfc:a Тема\"\n")
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(model.cards.isEmpty)
        #expect(model.storageNote?.contains("ссылки на письма должны быть списком") == true)
    }
}
