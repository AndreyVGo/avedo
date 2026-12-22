import Foundation
import Testing
@testable import DeskCore

struct TaskSuggestionTests {
    private func mailboxID(account: String = "iCloud", name: String = "INBOX") -> String {
        MailIdentity.mailbox(account: account, name: name)
    }

    private func makeLetter(
        subject: String = "",
        sender: String = "someone@example.com",
        messageID: String = "1",
        mailboxID: String? = nil,
        rfcID: String? = nil
    ) -> DeskLetter {
        DeskLetter(
            id: MailIdentity.letter(mailboxID: mailboxID ?? self.mailboxID(), messageID: messageID),
            mailboxID: mailboxID ?? self.mailboxID(),
            messageID: messageID,
            subject: subject,
            sender: sender,
            received: Date(timeIntervalSince1970: 0),
            read: false,
            flagged: false,
            rfcID: rfcID
        )
    }

    private func card(
        _ id: String,
        title: String = "",
        who: String? = nil,
        description: String = "",
        branches: [TaskBranch] = [],
        letters: [TaskLetterLink] = []
    ) -> WorkCard {
        WorkCard(
            id: id,
            title: title,
            column: .new,
            quadrant: 1,
            who: who,
            description: description,
            branches: branches,
            letters: letters
        )
    }

    private func suggest(
        _ letter: DeskLetter,
        cards: [WorkCard],
        people: [Person] = [],
        companies: [Company] = [],
        contracts: [ContractNode] = [],
        tree: [TreeNode] = [],
        linkedKeys: Set<String> = [],
        limit: Int = 5
    ) -> [TaskSuggestion] {
        TaskSuggestions.suggest(
            letter: letter,
            cards: cards,
            people: people,
            companies: companies,
            contracts: contracts,
            tree: tree,
            linkedKeys: linkedKeys,
            limit: limit
        )
    }

    // MARK: - Отправитель

    @Test func senderEmailMatchesResponsibleAndCustomer() throws {
        let letter = makeLetter(
            subject: "Приветствие",
            sender: "Иван Петров <IVAN@romashka.ru>"
        )
        let people = [
            Person(
                id: "p-ivan",
                name: "Иван Петров",
                kind: .employee,
                email: "ivan@romashka.ru",
                companyID: "c-romashka"
            ),
            Person(id: "p-other", name: "Другой", kind: .employee, email: "other@example.com"),
        ]
        let companies = [
            Company(id: "c-romashka", name: "Ромашка", kind: .customer),
        ]
        let cards = [
            card("T-1", title: "Отчёт", who: "Иван Петров"),
            card("T-2", title: "Договор", branches: [TaskBranch(kind: .customer, name: " ромашка ")]),
            card("T-3", title: "Посторонняя", who: "Другой"),
        ]

        let result = suggest(
            letter, cards: cards, people: people, companies: companies
        )
        let byID = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
        #expect(byID["T-1"]?.reason.contains("Ответственный: Иван Петров") == true)
        #expect(byID["T-2"]?.reason.contains("Заказчик: Ромашка") == true)
        #expect(byID["T-3"] == nil)
        #expect(result.count == 2)
    }

    @Test func senderWithoutAddressUsesRawSender() throws {
        let letter = makeLetter(subject: "Тема", sender: "ivan@romashka.ru")
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "IVAN@romashka.RU")]
        let cards = [card("T-1", title: "Задача", who: "Иван")]

        let result = suggest(letter, cards: cards, people: people)
        #expect(result.count == 1)
        #expect(result.first?.id == "T-1")
    }

    // MARK: - Слова темы

    @Test func subjectWordsMatchTitleAndDescription() throws {
        let letter = makeLetter(subject: "Договор поставки оборудования")
        let cards = [
            card("T-1", title: "Договор поставки"),
            card("T-2", title: "Разное", description: "Поставки оборудования под ключ"),
            card("T-3", title: "Другой проект"),
        ]

        let result = suggest(letter, cards: cards)
        let ids = Set(result.map(\.id))
        #expect(ids.contains("T-1"))
        #expect(ids.contains("T-2"))
        #expect(!ids.contains("T-3"))
        let t1 = try #require(result.first { $0.id == "T-1" })
        #expect(t1.reason.contains("Совпадение слов"))
        #expect(t1.reason.contains("договор"))
        #expect(t1.reason.contains("поставки"))
    }

    @Test func stopWordsAndSingleShortWordDoNotSuggest() throws {
        let letter = makeLetter(subject: "Добрый день, отчёт")
        let cards = [
            card("T-1", title: "Отчёт"),
            card("T-2", title: "Добрый клиент"),
            card("T-3", title: "День сурка"),
        ]

        let result = suggest(letter, cards: cards)
        // «отчёт» одно слово короче 6 букв, остальные слова — стоп-слова.
        #expect(result.isEmpty)
    }

    @Test func twoWordsPassThreshold() throws {
        let letter = makeLetter(subject: "Отчёт готов")
        let cards = [card("T-1", title: "Отчёт готов к сдаче")]

        let result = suggest(letter, cards: cards)
        #expect(result.map(\.id) == ["T-1"])
    }

    // MARK: - Номер в письме

    @Test func numberMatchesWholeTokenOnly() throws {
        let letter = makeLetter(subject: "Задача T-12 и договор D-120")
        let cards = [
            card("T-12", title: "Первая"),
            card("T-120", title: "Вторая"),
        ]

        let result = suggest(letter, cards: cards)
        #expect(result.map(\.id) == ["T-12"])
        #expect(result.first?.reason.contains("Номер в письме: T-12") == true)
    }

    @Test func numberMatchesContractAndTreeNode() throws {
        let letter = makeLetter(subject: "Счёт по D-001 и эпику PRJ-80")
        let cards = [
            card("T-1", title: "Договорная", branches: [TaskBranch(kind: .contract, name: "Договор D-001")]),
            card("T-2", title: "Эпичная", branches: [TaskBranch(kind: .project, name: "Задачи: уровни")]),
            card("T-3", title: "Посторонняя"),
        ]
        let contracts = [
            ContractNode(
                id: "D-001",
                kind: .contract,
                title: "Договор D-001",
                children: [ContractNode(id: "D-001-1", kind: .amendment, title: "ДС-1")]
            ),
        ]
        let tree = [
            TreeNode(id: "desk", kind: .project, name: "desk", children: [
                TreeNode(id: "PRJ-80", kind: .epic, name: "Задачи: уровни"),
            ]),
        ]

        let result = suggest(
            letter, cards: cards, contracts: contracts, tree: tree
        )
        let byID = Dictionary(uniqueKeysWithValues: result.map { ($0.id, $0) })
        #expect(byID["T-1"]?.reason.contains("Номер в письме: D-001") == true)
        #expect(byID["T-2"]?.reason.contains("Номер в письме: PRJ-80") == true)
        #expect(byID["T-3"] == nil)
    }

    // MARK: - Та же тема переписки

    @Test func sameNormalizedSubjectThread() throws {
        let letter = makeLetter(subject: "Fwd: Re: Договор поставки")
        let cards = [
            card("T-1", title: "Разное", letters: [
                TaskLetterLink(rfcID: "old@x", subject: "Ответ: договор поставки"),
            ]),
            card("T-2", title: "Разное", letters: [
                TaskLetterLink(rfcID: "other@x", subject: "Совсем другая тема"),
            ]),
        ]

        let result = suggest(letter, cards: cards)
        #expect(result.map(\.id) == ["T-1"])
        #expect(result.first?.reason.contains("Та же тема переписки") == true)
    }

    @Test func emptyLetterSubjectDoesNotSuggestBySubject() throws {
        let letter = makeLetter(subject: "")
        let cards = [
            card("T-1", title: "Разное", letters: [
                TaskLetterLink(rfcID: "old@x", subject: "Re:"),
            ]),
        ]

        #expect(suggest(letter, cards: cards).isEmpty)
    }

    // MARK: - Лимит, сортировка, дедуп, исключения

    @Test func limitAndSorting() throws {
        let letter = makeLetter(subject: "Тема", sender: "ivan@romashka.ru")
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "ivan@romashka.ru")]
        let cards = ["T-1", "T-2", "T-3", "T-4", "T-5", "T-6", "T-7"].map {
            card($0, title: "Задача", who: "Иван")
        }
        // Одна карточка получает две причины и должна быть первой.
        let extra = card("T-0", title: "Задача", who: "Иван", branches: [
            TaskBranch(kind: .customer, name: "Заказчик Иван"),
        ])
        var peopleWithCompany = people
        peopleWithCompany[0].companyID = "c-1"
        let companies = [Company(id: "c-1", name: "Заказчик Иван", kind: .customer)]

        let result = suggest(
            letter, cards: cards + [extra], people: peopleWithCompany, companies: companies
        )
        #expect(result.count == 5)
        #expect(result.first?.id == "T-0")
        #expect(result.dropFirst().map(\.id) == ["T-1", "T-2", "T-3", "T-4"])
        #expect(result.map(\.score) == result.map(\.score).sorted(by: >))
    }

    @Test func zeroLimitReturnsEmpty() throws {
        let letter = makeLetter(subject: "Договор поставки", sender: "ivan@romashka.ru")
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "ivan@romashka.ru")]
        let cards = [card("T-1", title: "Договор поставки", who: "Иван")]

        #expect(suggest(letter, cards: cards, people: people, limit: 0).isEmpty)
        #expect(suggest(letter, cards: cards, people: people, limit: -1).isEmpty)
    }

    @Test func dedupesCardIDsAndExcludesLinkedKeys() throws {
        let letter = makeLetter(subject: "Договор поставки", sender: "ivan@romashka.ru")
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "ivan@romashka.ru")]
        let cards = [
            card("T-1", title: "Договор поставки", who: "Иван"),
            card("T-1", title: "Договор поставки", who: "Иван"),
            card("T-2", title: "Договор поставки", who: "Иван"),
        ]

        let result = suggest(
            letter, cards: cards, people: people, linkedKeys: ["T-2"]
        )
        #expect(result.map(\.id) == ["T-1"])
        #expect(result.first?.reason.contains("Ответственный: Иван") == true)
        #expect(result.first?.reason.contains("Совпадение слов") == true)
    }

    @Test func excludesCardWithSameLetterLink() throws {
        let letter = makeLetter(
            subject: "Тема", sender: "ivan@romashka.ru", messageID: "42", rfcID: "<ABC@x>"
        )
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "ivan@romashka.ru")]
        let cards = [
            card("T-1", title: "Задача", who: "Иван", letters: [
                TaskLetterLink(rfcID: "<ABC@x>", subject: "Тема"),
            ]),
            card("T-2", title: "Задача", who: "Иван", letters: [
                TaskLetterLink(rfcID: "other@x", subject: "Тема"),
            ]),
            card("T-3", title: "Задача", who: "Иван"),
        ]

        let result = suggest(letter, cards: cards, people: people)
        #expect(result.map(\.id) == ["T-2", "T-3"])
    }

    @Test func excludesCardWithSameCompositeLetterLink() throws {
        let letter = makeLetter(subject: "Тема", sender: "ivan@romashka.ru", messageID: "42")
        let people = [Person(id: "p", name: "Иван", kind: .employee, email: "ivan@romashka.ru")]
        let cards = [
            card("T-1", title: "Задача", who: "Иван", letters: [
                TaskLetterLink(account: "iCloud", mailbox: "INBOX", appID: "42", subject: "Тема"),
            ]),
            card("T-2", title: "Задача", who: "Иван"),
        ]

        let result = suggest(letter, cards: cards, people: people)
        #expect(result.map(\.id) == ["T-2"])
    }

    @Test func emptyInputsReturnEmpty() throws {
        let letter = makeLetter(subject: "", sender: "")
        let empty = suggest(letter, cards: [])
        #expect(empty.isEmpty)

        let cardOnly = suggest(makeLetter(subject: "", sender: ""), cards: [card("T-1")])
        #expect(cardOnly.isEmpty)
    }
}
