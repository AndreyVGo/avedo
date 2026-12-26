import Foundation
import Testing
@testable import DeskCore

// MARK: - Глубокие ссылки

struct GlobalLinkTests {
    @Test func buildsAndParsesEverySupportedKind() throws {
        for kind in GlobalLinkKind.allCases {
            let link = try #require(GlobalLink(kind: kind, id: "id-1"))
            #expect(link.absoluteString == "avedo://open?kind=\(kind.rawValue)&id=id-1")
            #expect(GlobalLink(url: link.url) == link)
            #expect(GlobalLink(string: link.absoluteString) == link)
        }
    }

    @Test func percentEncodesSpacesCyrillicAndSpecialCharacters() throws {
        let id = "a b/c?d&e=f#g + договор"
        let link = try #require(GlobalLink(kind: .task, id: id))
        let raw = link.absoluteString
        #expect(raw.hasPrefix("avedo://open?kind=task&id="))
        #expect(!raw.contains(" "))
        #expect(!raw.contains("#"))
        #expect(raw.contains("%20"))
        #expect(raw.contains("%23"))
        #expect(raw.contains("%26"))
        #expect(raw.contains("%3D"))
        #expect(raw.contains("%D0"))
        #expect(raw.components(separatedBy: "&").count == 2)
        #expect(try #require(GlobalLink(url: link.url)).id == id)
        #expect(try #require(GlobalLink(string: raw)).id == id)
    }

    @Test func rejectsUnknownKindEmptyIDAndForeignSchemes() {
        #expect(GlobalLink(kind: .task, id: "") == nil)
        #expect(GlobalLink(kind: .task, id: "   ") == nil)
        #expect(GlobalLink(kind: .task, id: "\n\t") == nil)
        #expect(GlobalLink(string: "avedo://open?kind=bogus&id=1") == nil)
        #expect(GlobalLink(string: "avedo://open?kind=task") == nil)
        #expect(GlobalLink(string: "avedo://open?kind=task&id=") == nil)
        #expect(GlobalLink(string: "avedo://open?kind=task&id=%20") == nil)
        #expect(GlobalLink(string: "avedo://open?id=1") == nil)
        #expect(GlobalLink(string: "https://open?kind=task&id=1") == nil)
        #expect(GlobalLink(string: "other://open?kind=task&id=1") == nil)
        #expect(GlobalLink(string: "avedo://search?q=договор") == nil)
        #expect(GlobalLink(string: "not a url") == nil)
        #expect(SearchURL.query(from: URL(string: "avedo://search?q=договор")!) == "договор")
    }

    @Test func buildsFromSearchHitsButNotDecisions() throws {
        let project = try #require(GlobalLink(hit: GlobalSearchHit(kind: .project, sourceID: "c1", title: "Проект")))
        #expect(project.kind == .project)
        #expect(project.id == "c1")
        let person = try #require(GlobalLink(hit: GlobalSearchHit(kind: .person, sourceID: "p 1", title: "Человек")))
        #expect(person.absoluteString == "avedo://open?kind=person&id=p%201")
        #expect(GlobalLink(hit: GlobalSearchHit(kind: .decision, sourceID: "D-1", title: "Решение")) == nil)
    }

    @Test func mapsEveryKindToDeepLinkTarget() throws {
        #expect(try #require(GlobalLink(kind: .task, id: "T-1")).target == .task("T-1"))
        #expect(try #require(GlobalLink(kind: .note, id: "n1")).target == .note("n1"))
        #expect(try #require(GlobalLink(kind: .mail, id: "m1")).target == .mail("m1"))
        #expect(try #require(GlobalLink(kind: .project, id: "c1")).target == .project("c1"))
        #expect(try #require(GlobalLink(kind: .company, id: "co1")).target == .company("co1"))
        #expect(try #require(GlobalLink(kind: .person, id: "p1")).target == .person("p1"))
    }
}

// MARK: - Новые группы поиска

@MainActor
struct GlobalSearchCoverageLexiconTests {
    private func model(
        cards: [WorkCard] = [],
        contracts: [ContractNode] = [],
        companies: [Company] = [],
        people: [Person] = []
    ) -> DeskModel {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards
        snapshot.contracts = contracts
        snapshot.companies = companies
        snapshot.people = people
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.notesIndexFileURL = testTempURL(prefix: "search-coverage-notes", filename: "notes-index.json")
        model.notesFoldersFileURL = testTempURL(prefix: "search-coverage-folders", filename: "notes-folders.json")
        model.mailIndexFileURL = testTempURL(prefix: "search-coverage-mail", filename: "mail-index.json")
        return model
    }

    @Test func projectTreeMatchesTitlesKindsAndParticipantsRecursively() {
        let companies = [Company(id: "co1", name: "ООО Альфа", kind: .customer)]
        let people = [Person(id: "p1", name: "Иван Петров", kind: .employee)]
        let contracts = [
            ContractNode(
                id: "c1",
                kind: .contract,
                title: "Ремонт офиса",
                participants: [
                    ProjectParticipant(kind: .company, entityID: "co1", role: .customer),
                    ProjectParticipant(kind: .person, entityID: "p1", role: .employee),
                ],
                children: [
                    ContractNode(
                        id: "c2",
                        kind: .amendment,
                        title: "Кровля",
                        participants: [
                            ProjectParticipant(kind: .person, entityID: "p1", role: .contractor)
                        ]
                    )
                ]
            )
        ]

        let byTitle = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: people, query: "кров", limit: 8
        )
        #expect(byTitle.map(\.sourceID) == ["c2"])
        #expect(byTitle.first?.id == "project:c2")
        #expect(byTitle.first?.excerpt.contains("Доп. соглашение") == true)
        #expect(byTitle.first?.excerpt.contains("Иван Петров") == true)

        let byCompany = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: people, query: "альфа", limit: 8
        )
        #expect(byCompany.map(\.sourceID) == ["c1"])
        #expect(byCompany.first?.excerpt.contains("Договор") == true)
        #expect(byCompany.first?.excerpt.contains("ООО Альфа") == true)

        let byRole = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: people, query: "подрядчик", limit: 8
        )
        #expect(byRole.map(\.sourceID) == ["c2"])

        let byKind = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: people, query: "договор", limit: 8
        )
        #expect(byKind.map(\.sourceID) == ["c1"])
    }

    @Test func projectsSkipEmptyTitlesButKeepChildren() {
        let contracts = [
            ContractNode(
                id: "empty",
                kind: .contract,
                title: "   ",
                children: [
                    ContractNode(id: "child", kind: .epic, title: "Дочерний эпик")
                ]
            )
        ]
        let hits = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: [], people: [], query: "эпик", limit: 8
        )
        #expect(hits.map(\.sourceID) == ["child"])
        let emptyTitle = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: [], people: [], query: "   ", limit: 8
        )
        #expect(emptyTitle.isEmpty)
    }

    @Test func projectsRankByTitleThenLimitsAndDeduplicates() {
        let companies = [Company(id: "co1", name: "Омега", kind: .customer)]
        let contracts = [
            ContractNode(
                id: "a",
                kind: .contract,
                title: "Бета",
                participants: [ProjectParticipant(kind: .company, entityID: "co1", role: .customer)]
            ),
            ContractNode(id: "b", kind: .contract, title: "Омега первый"),
            ContractNode(id: "dup", kind: .contract, title: "Омега второй"),
            ContractNode(id: "c", kind: .contract, title: "Омега дубль"),
            ContractNode(id: "d", kind: .contract, title: "Омега ещё"),
        ]
        let all = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: [], query: "омега", limit: 8
        )
        #expect(all.map(\.sourceID) == ["dup", "c", "d", "b", "a"])
        #expect(all.allSatisfy { $0.id.hasPrefix("project:") })
        #expect(Set(all.map(\.id)).count == all.count)

        let limited = GlobalSearchLexicon.projectHits(
            contracts: contracts, companies: companies, people: [], query: "омега", limit: 2
        )
        #expect(limited.count == 2)
        #expect(limited.map(\.sourceID) == ["dup", "c"])
    }

    @Test func companiesMatchNameKindContactsAndNote() {
        let companies = [
            Company(id: "co1", name: "Альфа", kind: .customer, email: "info@alpha.ru", phone: "+7 999", note: "поставка"),
            Company(id: "co2", name: "Бета", kind: .vendor, email: "sales@beta.ru", phone: "+7 888", note: "подряд"),
            Company(id: "co3", name: "   ", kind: .other, email: "alpha@empty.ru"),
        ]
        let byName = GlobalSearchLexicon.companyHits(companies: companies, query: "альфа", limit: 8)
        #expect(byName.map(\.sourceID) == ["co1"])
        #expect(byName.first?.id == "company:co1")
        #expect(byName.first?.excerpt.contains("Заказчик") == true)
        #expect(byName.first?.excerpt.contains("info@alpha.ru") == true)

        let byEmail = GlobalSearchLexicon.companyHits(companies: companies, query: "sales@beta", limit: 8)
        #expect(byEmail.map(\.sourceID) == ["co2"])
        let byPhone = GlobalSearchLexicon.companyHits(companies: companies, query: "7 888", limit: 8)
        #expect(byPhone.map(\.sourceID) == ["co2"])
        let byNote = GlobalSearchLexicon.companyHits(companies: companies, query: "поставка", limit: 8)
        #expect(byNote.map(\.sourceID) == ["co1"])
        let byKind = GlobalSearchLexicon.companyHits(companies: companies, query: "вендор", limit: 8)
        #expect(byKind.map(\.sourceID) == ["co2"])
        #expect(GlobalSearchLexicon.companyHits(companies: companies, query: "пусто", limit: 8).isEmpty)
    }

    @Test func peopleMatchCompanyNameKindContactsAndNote() {
        let companies = [Company(id: "co1", name: "Альфа", kind: .customer)]
        let people = [
            Person(
                id: "p1",
                name: "Иван Петров",
                kind: .employee,
                email: "ivan@alpha.ru",
                phone: "+7 123",
                note: "договор",
                companyID: "co1"
            ),
            Person(id: "p2", name: "   ", kind: .other, email: "empty@alpha.ru"),
        ]
        let byName = GlobalSearchLexicon.personHits(people: people, companies: companies, query: "иван", limit: 8)
        #expect(byName.map(\.sourceID) == ["p1"])
        #expect(byName.first?.id == "person:p1")
        #expect(byName.first?.excerpt.contains("Альфа") == true)
        #expect(byName.first?.excerpt.contains("ivan@alpha.ru") == true)

        let byCompany = GlobalSearchLexicon.personHits(people: people, companies: companies, query: "альфа", limit: 8)
        #expect(byCompany.map(\.sourceID) == ["p1"])
        let byPhone = GlobalSearchLexicon.personHits(people: people, companies: companies, query: "+7 123", limit: 8)
        #expect(byPhone.map(\.sourceID) == ["p1"])
        let byNote = GlobalSearchLexicon.personHits(people: people, companies: companies, query: "договор", limit: 8)
        #expect(byNote.map(\.sourceID) == ["p1"])
        let byKind = GlobalSearchLexicon.personHits(people: people, companies: companies, query: "сотрудник", limit: 8)
        #expect(byKind.map(\.sourceID) == ["p1"])
        #expect(GlobalSearchLexicon.personHits(people: people, companies: companies, query: "пусто", limit: 8).isEmpty)
    }

    @Test func peopleAndCompaniesRespectLimitAndTitleRank() {
        let companies = [
            Company(id: "a", name: "Бета", kind: .customer, note: "омега"),
            Company(id: "b", name: "Омега первая", kind: .customer),
            Company(id: "c", name: "Омега вторая", kind: .customer),
        ]
        let hits = GlobalSearchLexicon.companyHits(companies: companies, query: "омега", limit: 2)
        #expect(hits.map(\.sourceID) == ["c", "b"])

        let people = [
            Person(id: "a", name: "Бета", kind: .other, note: "омега"),
            Person(id: "b", name: "Омега первый", kind: .other),
            Person(id: "c", name: "Омега второй", kind: .other),
        ]
        let personHits = GlobalSearchLexicon.personHits(people: people, query: "омега", limit: 2)
        #expect(personHits.map(\.sourceID) == ["c", "b"])
    }
}

// MARK: - Сессия, порядок, кэш, открытие

@MainActor
struct GlobalSearchCoverageSessionTests {
    private func model(
        cards: [WorkCard] = [],
        contracts: [ContractNode] = [],
        companies: [Company] = [],
        people: [Person] = [],
        decisions: [Decision] = []
    ) -> DeskModel {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = cards
        snapshot.contracts = contracts
        snapshot.companies = companies
        snapshot.people = people
        snapshot.decisions = decisions
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.notesIndexFileURL = testTempURL(prefix: "search-coverage-notes", filename: "notes-index.json")
        model.notesFoldersFileURL = testTempURL(prefix: "search-coverage-folders", filename: "notes-folders.json")
        model.mailIndexFileURL = testTempURL(prefix: "search-coverage-mail", filename: "mail-index.json")
        return model
    }

    private func session(_ model: DeskModel) -> GlobalSearchSession {
        GlobalSearchSession(
            model: model,
            debounce: .milliseconds(10),
            semanticDebounce: .milliseconds(10)
        )
    }

    @Test func newGroupsFollowFixedOrderAndHaveNoSemanticRows() async {
        let model = model(
            cards: [WorkCard(id: "T-1", title: "Омега задача", column: .new, quadrant: 1)],
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Омега проект")],
            companies: [Company(id: "co1", name: "Омега компания", kind: .customer)],
            people: [Person(id: "p1", name: "Омега человек", kind: .employee)],
            decisions: [Decision(id: "D-1", group: .manage, kind: "Выбрать", title: "Омега решение", options: ["Омега"])]
        )
        model.notesIndexEntries = [
            "n1": NotesIndexEntry(
                id: "n1", folderID: "", account: "", folderName: "Работа",
                title: "Омега заметка", created: 1, modified: 2, body: "текст"
            ),
        ]
        model.mailIndexEntries = [
            "m1": MailIndexEntry(
                subject: "Омега письмо", sender: "a@b.c", received: 2,
                mailboxID: "box", messageID: "1", body: "текст"
            ),
        ]

        let session = session(model)
        session.query = "омега"
        await session.waitForSearch()

        let kinds: [GlobalSearchKind] = session.groups.map(\.kind)
        #expect(kinds == [
            .task, .project, .note, .mail, .company, .person, .decision,
        ])
        for kind in [GlobalSearchKind.project, .company, .person] {
            let hits = session.groups.first { $0.kind == kind }?.hits ?? []
            #expect(!hits.isEmpty)
            #expect(hits.allSatisfy { !$0.semantic })
        }
        #expect(GlobalSearchKind.project.supportsSemantic == false)
        #expect(GlobalSearchKind.company.supportsSemantic == false)
        #expect(GlobalSearchKind.person.supportsSemantic == false)
        #expect(GlobalSearchKind.task.supportsSemantic)
        #expect(GlobalSearchKind.project.groupTitle == deskLocalized("Проекты"))
        #expect(GlobalSearchKind.company.groupTitle == deskLocalized("Компании"))
        #expect(GlobalSearchKind.person.groupTitle == deskLocalized("Контакты"))
        #expect(GlobalSearchKind.project.itemTitle == deskLocalized("Проект"))
        #expect(GlobalSearchKind.company.itemTitle == deskLocalized("Компания"))
        #expect(GlobalSearchKind.person.itemTitle == deskLocalized("Контакт"))
    }

    @Test func groupLimitAppliesToNewGroups() async {
        let companies = (1 ... 12).map {
            Company(id: "co\($0)", name: "Омега \($0)", kind: .customer)
        }
        let people = (1 ... 12).map {
            Person(id: "p\($0)", name: "Омега человек \($0)", kind: .employee)
        }
        let contracts = (1 ... 12).map {
            ContractNode(id: "c\($0)", kind: .contract, title: "Омега проект \($0)")
        }
        let model = model(contracts: contracts, companies: companies, people: people)
        let session = session(model)
        session.query = "омега"
        await session.waitForSearch()

        for kind in [GlobalSearchKind.project, .company, .person] {
            #expect(session.groups.first { $0.kind == kind }?.hits.count == GlobalSearchSession.groupLimit)
        }
    }

    @Test func preparedCacheInvalidatesWhenContractsCompaniesOrPeopleChange() {
        let cache = GlobalSearchPreparedCache()
        func snapshot(
            contracts: [ContractNode] = [],
            companies: [Company] = [],
            people: [Person] = [],
            contractsKey: Int = 0,
            companiesKey: Int = 0,
            peopleKey: Int = 0,
            token: Int
        ) -> GlobalSearchSnapshot {
            GlobalSearchSnapshot(
                cards: [],
                notesPicture: [],
                noteEntries: [:],
                mailEntries: [:],
                legacySemanticMailIDs: [],
                decisions: [],
                contracts: contracts,
                companies: companies,
                people: people,
                preparedCache: cache,
                cacheKey: GlobalSearchCacheKey(
                    cards: 0,
                    decisions: 0,
                    notesIndex: 0,
                    notesPicture: 0,
                    contracts: contractsKey,
                    companies: companiesKey,
                    people: peopleKey
                ),
                cacheToken: token
            )
        }

        let empty = snapshot(token: 1)
        #expect(GlobalSearchLexicon.groups(snapshot: empty, query: "новый", limit: 8).isEmpty)

        let withProject = snapshot(
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Новый проект")],
            contractsKey: 1,
            token: 2
        )
        #expect(GlobalSearchLexicon.groups(snapshot: withProject, query: "новый", limit: 8).map(\.kind) == [.project])

        let withCompany = snapshot(
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Новый проект")],
            companies: [Company(id: "co1", name: "Новый заказчик", kind: .customer)],
            contractsKey: 1,
            companiesKey: 1,
            token: 3
        )
        #expect(GlobalSearchLexicon.groups(snapshot: withCompany, query: "новый", limit: 8).map(\.kind) == [.project, .company])

        let withPerson = snapshot(
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Новый проект")],
            companies: [Company(id: "co1", name: "Новый заказчик", kind: .customer)],
            people: [Person(id: "p1", name: "Новый человек", kind: .employee)],
            contractsKey: 1,
            companiesKey: 1,
            peopleKey: 1,
            token: 4
        )
        #expect(
            GlobalSearchLexicon.groups(snapshot: withPerson, query: "новый", limit: 8).map(\.kind)
                == [.project, .company, .person]
        )
    }

    @Test func captureKeyTracksVersionChangesOfDirectories() {
        let model = model()
        let first = GlobalSearchSnapshot.capture(model: model, query: "x").cacheKey
        model.contracts = [ContractNode(id: "c1", kind: .contract, title: "Проект")]
        let second = GlobalSearchSnapshot.capture(model: model, query: "x").cacheKey
        #expect(first != second)
        model.companies = [Company(id: "co1", name: "Компания", kind: .customer)]
        let third = GlobalSearchSnapshot.capture(model: model, query: "x").cacheKey
        #expect(second != third)
        model.people = [Person(id: "p1", name: "Человек", kind: .employee)]
        let fourth = GlobalSearchSnapshot.capture(model: model, query: "x").cacheKey
        #expect(third != fourth)
        #expect(first?.contracts == 0)
        #expect(fourth?.contracts == 1)
        #expect(fourth?.companies == 1)
        #expect(fourth?.people == 1)
    }

    @Test func openingProjectCompanyAndPersonKeepsQueryChannelAndBoard() async {
        let model = model(
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Омега проект")],
            companies: [Company(id: "co1", name: "Омега компания", kind: .customer)],
            people: [Person(id: "p1", name: "Омега человек", kind: .employee, companyID: "co1")]
        )
        model.query = "сохранить"
        let channel = ChannelText(id: "channel-1", title: "Чат", text: "Текст чата")
        model.channelText = channel
        let boardBefore = model.filteredCards
        let session = session(model)
        session.query = "омега"
        await session.waitForSearch()

        guard let projectHit = session.groups.first(where: { $0.kind == .project })?.hits.first,
              let companyHit = session.groups.first(where: { $0.kind == .company })?.hits.first,
              let personHit = session.groups.first(where: { $0.kind == .person })?.hits.first else {
            Issue.record("нет новых групп в выдаче")
            return
        }

        session.open(projectHit)
        #expect(model.place.section == .contracts)
        #expect(model.openContractID == "c1")
        #expect(model.takeOpenContractID() == "c1")
        #expect(model.openContractID == nil)
        #expect(model.query == "сохранить")
        #expect(model.channelText == channel)
        #expect(model.filteredCards == boardBefore)

        session.open(companyHit)
        #expect(model.place.section == .companies)
        #expect(model.openCompanyID == "co1")
        #expect(model.takeOpenCompanyID() == "co1")
        #expect(model.query == "сохранить")
        #expect(model.channelText == channel)

        session.open(personHit)
        #expect(model.place.section == .people)
        #expect(model.openPersonID == "p1")
        #expect(model.takeOpenPersonID() == "p1")
        #expect(model.query == "сохранить")
        #expect(model.channelText == channel)
        #expect(model.filteredCards == boardBefore)
    }

    @Test func openingMissingCardChangesNothing() {
        let model = model()
        let place = model.place
        model.openGlobalSearchHit(GlobalSearchHit(kind: .project, sourceID: "missing", title: ""))
        model.openGlobalSearchHit(GlobalSearchHit(kind: .company, sourceID: "missing", title: ""))
        model.openGlobalSearchHit(GlobalSearchHit(kind: .person, sourceID: "missing", title: ""))
        #expect(model.place == place)
        #expect(model.openContractID == nil)
        #expect(model.openCompanyID == nil)
        #expect(model.openPersonID == nil)
    }

    // MARK: - Быстрые действия

    @Test func createTaskFromQueryCreatesOpensAndKeepsQueryAndChannel() {
        let model = model(cards: [
            WorkCard(id: "T-1", title: "Старая задача", column: .new, quadrant: 1),
        ])
        model.query = "сохранить запрос"
        let channel = ChannelText(id: "channel-1", title: "Чат", text: "Текст чата")
        model.channelText = channel
        let before = model.cards.count

        #expect(model.createTaskFromGlobalSearch("   ") == nil)
        #expect(model.createTaskFromGlobalSearch("\n\t") == nil)
        #expect(model.cards.count == before)

        let id = model.createTaskFromGlobalSearch("  Новая задача из поиска  ")
        #expect(id != nil)
        #expect(model.cards.count == before + 1)
        #expect(model.card(id ?? "")?.title == "Новая задача из поиска")
        #expect(model.card(id ?? "")?.column == .new)
        #expect(model.place.section == .tasks)
        #expect(model.place.cardID == id)
        #expect(model.taskWindowID == id)
        #expect(model.query == "сохранить запрос")
        #expect(model.channelText == channel)
    }

    @Test func createTaskFromQueryCapsTitleLength() {
        let model = model()
        let long = String(repeating: "а", count: 260)
        let id = model.createTaskFromGlobalSearch("  \(long)  ")
        let title = model.card(id ?? "")?.title ?? ""
        #expect(title.count == GlobalSearchSession.createTaskTitleLimit)
        #expect(title == String(repeating: "а", count: GlobalSearchSession.createTaskTitleLimit))
    }

    @Test func sessionCreateTaskUsesCurrentQuery() async {
        let model = model()
        model.query = "запрос модели"
        let channel = ChannelText(id: "c1", title: "Чат", text: "Текст")
        model.channelText = channel
        let session = session(model)
        session.query = "  "

        #expect(session.createTaskFromQuery() == nil)

        session.query = "  Задача из панели  "
        let id = session.createTaskFromQuery()
        #expect(id != nil)
        #expect(model.card(id ?? "")?.title == "Задача из панели")
        #expect(model.query == "запрос модели")
        #expect(model.channelText == channel)
        #expect(session.query == "  Задача из панели  ")
    }

    // MARK: - Spotlight / глубокие ссылки на модели

    @Test func spotlightTargetsOpenProjectCompanyAndPersonCards() async {
        let model = model(
            contracts: [ContractNode(id: "c1", kind: .contract, title: "Проект")],
            companies: [Company(id: "co1", name: "Компания", kind: .customer)],
            people: [Person(id: "p1", name: "Человек", kind: .employee)]
        )
        model.query = "прежний запрос"
        let channel = ChannelText(id: "c1", title: "Чат", text: "Текст")
        model.channelText = channel

        #expect(await model.openSpotlightTarget(.project("c1")))
        #expect(model.place.section == .contracts)
        #expect(model.openContractID == "c1")
        #expect(model.takeOpenContractID() == "c1")
        #expect(model.query == "прежний запрос")
        #expect(model.channelText == channel)

        #expect(await model.openSpotlightTarget(.company("co1")))
        #expect(model.place.section == .companies)
        #expect(model.openCompanyID == "co1")
        #expect(model.takeOpenCompanyID() == "co1")
        #expect(model.query == "прежний запрос")
        #expect(model.channelText == channel)

        #expect(await model.openSpotlightTarget(.person("p1")))
        #expect(model.place.section == .people)
        #expect(model.openPersonID == "p1")
        #expect(model.takeOpenPersonID() == "p1")
        #expect(model.query == "прежний запрос")
        #expect(model.channelText == channel)

        let place = model.place
        #expect(await model.openSpotlightTarget(.project("missing")) == false)
        #expect(await model.openSpotlightTarget(.company("missing")) == false)
        #expect(await model.openSpotlightTarget(.person("missing")) == false)
        #expect(model.place == place)
        #expect(model.query == "прежний запрос")
        #expect(model.channelText == channel)
    }
}
