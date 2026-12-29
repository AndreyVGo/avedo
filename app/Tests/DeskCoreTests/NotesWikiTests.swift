import Foundation
import Testing
@testable import DeskCore

@MainActor
private final class FakeWikiNotes: NotesStoring {
    var folders: [DeskNoteFolder] = []
    var notes: [DeskNoteSummary] = []
    var bodies: [String: DeskNoteBody] = [:]
    var failLoad = false
    var failEnsure = false
    var failRename = false
    var failCreate = false
    var failMove = false
    private(set) var loadCalls = 0
    private(set) var ensureCalls: [(account: String?, parentID: String?, name: String)] = []
    private(set) var renameCalls: [(id: String, name: String)] = []
    private(set) var created: [(title: String, html: String, folderID: String?)] = []
    private(set) var moves: [(id: String, folderID: String)] = []
    private var nextFolder = 1
    private var nextNote = 1

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        loadCalls += 1
        if failLoad {
            update(nil)
            return
        }
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (DeskNoteBody?) -> Void) {
        if let body = bodies[id] {
            update(body)
            return
        }
        guard let note = notes.first(where: { $0.id == id }) else {
            update(nil)
            return
        }
        update(DeskNoteBody(
            id: note.id,
            title: note.title,
            plaintext: "Текст «\(note.title)»",
            html: "<p>Текст «\(note.title)»</p>",
            attachments: 0,
            summary: note
        ))
    }

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        created.append((title, html, folderID))
        if failCreate {
            update(nil)
            return
        }
        guard let folderID, let folder = folders.first(where: { $0.id == folderID }) else {
            update(nil)
            return
        }
        let id = "n-new-\(nextNote)"
        nextNote += 1
        let now = 1_800_000_000.0 + Double(notes.count)
        let summary = DeskNoteSummary(
            id: id,
            folderID: folder.id,
            account: folder.account,
            folderName: folder.name,
            title: title,
            created: now,
            modified: now,
            protected: false
        )
        notes.append(summary)
        update(summary)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(true)
    }

    func update(id: String, title: String, html: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        update(nil)
    }

    func delete(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }

    func move(id: String, folderID: String, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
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
        update(summary)
    }

    func createFolder(name: String, account: String?, update: @escaping @MainActor (DeskNoteFolder?) -> Void) {
        update(nil)
    }

    func ensureFolder(
        account: String?,
        parentID: String?,
        name: String,
        update: @escaping @MainActor (DeskNoteFolder?) -> Void
    ) {
        ensureCalls.append((account, parentID, name))
        if failEnsure {
            update(nil)
            return
        }
        let resolved: String
        if let account, !account.isEmpty {
            resolved = account
        } else if folders.contains(where: { $0.account == "iCloud" }) {
            resolved = "iCloud"
        } else {
            resolved = folders.first?.account ?? "iCloud"
        }
        let parent = (parentID?.isEmpty ?? true) ? nil : parentID
        if let existing = folders.first(where: { $0.name == name && $0.parentID == parent && $0.account == resolved }) {
            update(existing)
            return
        }
        let folder = DeskNoteFolder(
            id: "f-auto-\(nextFolder)",
            account: resolved,
            name: name,
            parentID: parent
        )
        nextFolder += 1
        folders.append(folder)
        update(folder)
    }

    func renameFolder(id: String, name: String, update: @escaping @MainActor (DeskNoteFolder?) -> Void) {
        renameCalls.append((id, name))
        if failRename {
            update(nil)
            return
        }
        guard let index = folders.firstIndex(where: { $0.id == id }) else {
            update(nil)
            return
        }
        folders[index].name = name
        update(folders[index])
    }
}

@MainActor
private final class OldStyleNotes: NotesStoring {
    var folders: [DeskNoteFolder] = []
    var notes: [DeskNoteSummary] = []
    private(set) var created: [String?] = []

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        update(NotesPicture(folders: folders, notes: notes))
    }

    func read(id: String, update: @escaping @MainActor (DeskNoteBody?) -> Void) {
        update(nil)
    }

    func create(title: String, html: String, folderID: String?, update: @escaping @MainActor (DeskNoteSummary?) -> Void) {
        created.append(folderID)
        update(nil)
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        update(false)
    }
}

@MainActor
struct NotesWikiTests {
    private func temporaryFile(_ name: String) -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-notes-wiki-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent(name)
    }

    private func folder(
        _ id: String,
        _ name: String,
        parent: String? = nil,
        account: String = "iCloud"
    ) -> DeskNoteFolder {
        DeskNoteFolder(id: id, account: account, name: name, parentID: parent)
    }

    private func note(
        _ id: String,
        _ title: String,
        in folder: DeskNoteFolder,
        modified: Double = 1_765_900_000
    ) -> DeskNoteSummary {
        DeskNoteSummary(
            id: id,
            folderID: folder.id,
            account: folder.account,
            folderName: folder.name,
            title: title,
            created: 1,
            modified: modified,
            protected: false
        )
    }

    private func entry(
        _ kind: String,
        _ entityID: String,
        folderID: String,
        name: String,
        parentEntityKey: String? = nil,
        parentID: String? = nil,
        account: String = "iCloud"
    ) -> NotesFolderEntry {
        NotesFolderEntry(
            entityKind: kind,
            entityID: entityID,
            folderID: folderID,
            name: name,
            account: account,
            parentEntityKey: parentEntityKey,
            parentID: parentID
        )
    }

    private func openWiki(
        companies: [Company],
        contracts: [ContractNode],
        tree: [TreeNode] = [],
        folders: [DeskNoteFolder] = [],
        notes: [DeskNoteSummary] = [],
        map: NotesFolderMap = NotesFolderMap(),
        foldersFile: URL? = nil
    ) -> (model: DeskModel, gate: FakeWikiNotes, foldersFile: URL) {
        let foldersURL = foldersFile ?? temporaryFile("notes-folders.json")
        if !map.isEmpty {
            map.save(to: foldersURL)
        }
        let model = DeskModel.sample()
        model.companies = companies
        model.contracts = contracts
        model.tree = tree
        model.notesIndexFileURL = temporaryFile("notes-index.json")
        model.notesFoldersFileURL = foldersURL
        let gate = FakeWikiNotes()
        gate.folders = folders
        gate.notes = notes
        model.use(gate)
        model.show(section: .notes)
        return (model, gate, foldersURL)
    }

    // MARK: - Маппинг

    @Test func folderMapRoundTripSavesAtomicallyAndLoads() throws {
        let url = temporaryFile("notes-folders.json")
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-c1", name: "АО «Заказчик»"))
        map.upsert(entry("contract", "d1", folderID: "f-d1", name: "Договор D-1", parentEntityKey: "company:c1", parentID: "f-c1"))
        map.save(to: url)

        let loaded = NotesFolderMap.load(from: url)
        #expect(loaded == map)
        #expect(loaded.root?.folderID == "f-root")
        #expect(loaded.entry(entityKind: "company", entityID: "c1")?.folderID == "f-c1")
        #expect(loaded.entry(forFolderID: "f-d1")?.entityID == "d1")
        #expect(loaded.folderIDs == ["f-c1", "f-d1"])

        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(raw.contains("\"folderID\" : \"f-root\""))
        #expect(raw.contains("\"entries\""))

        var updated = loaded
        updated.remove(entityKind: "company", entityID: "c1")
        updated.save(to: url)
        let reloaded = NotesFolderMap.load(from: url)
        #expect(reloaded.entry(entityKind: "company", entityID: "c1") == nil)
        #expect(reloaded.entries.count == 1)
    }

    @Test func folderMapMissingOrCorruptIsEmptyAndNilURLDoesNotTouchDisk() throws {
        let missing = temporaryFile("notes-folders.json")
        #expect(NotesFolderMap.load(from: missing).isEmpty)
        #expect(NotesFolderMap.load(from: nil).isEmpty)

        let corrupt = temporaryFile("notes-folders.json")
        try FileManager.default.createDirectory(at: corrupt.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ это не json".utf8).write(to: corrupt)
        #expect(NotesFolderMap.load(from: corrupt).isEmpty)

        let empty = temporaryFile("notes-folders.json")
        try FileManager.default.createDirectory(at: empty.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: empty)
        #expect(NotesFolderMap.load(from: empty).isEmpty)

        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.save(to: nil)
        #expect(NotesFolderMap.load(from: missing).isEmpty)
    }

    @Test func folderMapNormalizesBrokenEntries() throws {
        let url = temporaryFile("notes-folders.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let json = """
        {
          "root": {"account": "iCloud", "folderID": "", "name": "Пусто"},
          "entries": {
            "company:c1": {"entityKind": "company", "entityID": "c1", "folderID": "f-c1", "name": "Компания", "account": "iCloud"},
            "broken": {"entityKind": "contract", "entityID": "d1", "folderID": "", "name": "Без папки"}
          }
        }
        """
        try Data(json.utf8).write(to: url)
        let map = NotesFolderMap.load(from: url)
        #expect(map.root == nil)
        #expect(map.entries.keys.sorted() == ["company:c1"])
        #expect(map.entry(entityKind: "company", entityID: "c1")?.entityKey == "company:c1")
    }

    @Test func folderNameSanitizer() {
        #expect(NotesWiki.folderName("  АО / «Ромашка»   тест ", fallback: "x") == "АО - «Ромашка» тест")
        #expect(NotesWiki.folderName("   ", fallback: "id-42") == "id-42")
        #expect(NotesWiki.folderName("", fallback: "") == "Без названия")
        #expect(NotesWiki.folderName("", fallback: "id/7") == "id-7")
        #expect(NotesWiki.folderName("A\n  B\tC") == "A B C")
    }

    // MARK: - Дерево

    private struct TreeFixture {
        let companies = [
            Company(id: "c1", name: "АО «Заказчик»", kind: .customer),
            Company(id: "c2", name: "ООО «Вендор»", kind: .vendor),
        ]
        let contracts = [
            ContractNode(id: "d1", kind: .contract, title: "Договор D-1", companyID: "c1", children: [
                ContractNode(id: "d1-am", kind: .amendment, title: "ДС № 1"),
                ContractNode(id: "d1-app", kind: .appendix, title: "Приложение № 1"),
                ContractNode(id: "d1-work", kind: .work, title: "Работа № 1"),
                ContractNode(id: "d1-ep", kind: .epic, title: "Эпик 1", children: [
                    ContractNode(id: "d1-ep-app", kind: .appendix, title: "Приложение к эпику"),
                ]),
            ]),
            ContractNode(id: "d2", kind: .contract, title: "Договор D-2", companyID: "c2"),
            ContractNode(id: "d3", kind: .contract, title: "Договор без компании"),
            ContractNode(id: "d4", kind: .contract, title: "Договор с чужой компанией", companyID: "missing"),
        ]
        let tree = [
            TreeNode(id: "p1", kind: .project, name: "Проект 1", children: [
                TreeNode(id: "p1-e1", kind: .epic, name: "Эпик дерева", children: [
                    TreeNode(id: "p1-e1-e2", kind: .epic, name: "Вложенный эпик"),
                    TreeNode(id: "p1-e1-f1", kind: .feature, name: "Фича", children: [
                        TreeNode(id: "p1-e1-f1-t1", kind: .task, name: "Задача"),
                    ]),
                ]),
            ]),
            TreeNode(id: "p2", kind: .project, name: "Проект 2"),
        ]
    }

    @Test func treeBuildsCompaniesContractsChildrenAndProjects() {
        let fixture = TreeFixture()
        let folders = [
            folder("f-root", "Avedo"),
            folder("g-companies", "Заказчики и контрагенты", parent: "f-root"),
            folder("f-c1", "АО «Заказчик»", parent: "g-companies"),
            folder("g-c1-contracts", "Договоры", parent: "f-c1"),
            folder("f-d1", "Договор D-1", parent: "g-c1-contracts"),
            folder("g-d1-app", "Приложения", parent: "f-d1"),
            folder("f-d1-app1", "Приложение № 1", parent: "g-d1-app"),
            folder("g-d1-ep", "Эпики", parent: "f-d1"),
            folder("f-d1-ep1", "Эпик 1", parent: "g-d1-ep"),
            folder("g-ep1-app", "Приложения", parent: "f-d1-ep1"),
            folder("f-ep1-app1", "Приложение к эпику", parent: "g-ep1-app"),
            folder("f-manual", "Ручная под компанией", parent: "f-c1"),
            folder("f-manual-root", "Ручная под корнем", parent: "f-root"),
            folder("f-personal", "Заметки"),
            folder("f-personal-sub", "Вложенная", parent: "f-personal"),
            folder("g-projects", "Проекты", parent: "f-root"),
            folder("f-p1", "Проект 1", parent: "g-projects"),
            folder("f-p1e1", "Эпик дерева", parent: "f-p1"),
        ]
        let notes = [
            note("n-c1", "Заметка компании", in: folders[2], modified: 10),
            note("n-c1", "Дубль компании", in: folders[2], modified: 10),
            note("n-d1", "Заметка договора", in: folders[4], modified: 11),
            note("n-d1-app", "Заметка приложения", in: folders[6], modified: 12),
            note("n-nested", "Заметка ручной папки", in: folders[11], modified: 13),
            note("n-ep-app", "Заметка приложения эпика", in: folders[10], modified: 14),
            note("n-root", "Заметка в корне", in: folders[0], modified: 15),
            note("n-manual-root", "Заметка под корнем", in: folders[12], modified: 16),
            note("n-personal", "Личная заметка", in: folders[13], modified: 17),
            note("n-personal-sub", "Вложенная заметка", in: folders[14], modified: 18),
            note("n-project", "Заметка проекта", in: folders[16], modified: 19),
            note("n-ep", "Заметка эпика", in: folders[17], modified: 20),
        ]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-c1", name: "АО «Заказчик»", parentID: "g-companies"))
        map.upsert(entry("contract", "d1", folderID: "f-d1", name: "Договор D-1", parentEntityKey: "company:c1", parentID: "g-c1-contracts"))
        map.upsert(entry("contractNode", "d1-app", folderID: "f-d1-app1", name: "Приложение № 1", parentEntityKey: "contract:d1", parentID: "g-d1-app"))
        map.upsert(entry("contractNode", "d1-ep", folderID: "f-d1-ep1", name: "Эпик 1", parentEntityKey: "contract:d1", parentID: "g-d1-ep"))
        map.upsert(entry("contractNode", "d1-ep-app", folderID: "f-ep1-app1", name: "Приложение к эпику", parentEntityKey: "contractNode:d1-ep", parentID: "g-ep1-app"))
        map.upsert(entry("treeNode", "p1", folderID: "f-p1", name: "Проект 1", parentID: "g-projects"))
        map.upsert(entry("treeNode", "p1-e1", folderID: "f-p1e1", name: "Эпик дерева", parentEntityKey: "treeNode:p1", parentID: "f-p1"))

        let (model, _, _) = openWiki(
            companies: fixture.companies,
            contracts: fixture.contracts,
            tree: fixture.tree,
            folders: folders,
            notes: notes,
            map: map
        )

        let snapshot = model.notesWikiSnapshot
        #expect(snapshot.roots.map(\.id) == ["all", "unlinked", "otherFolders", "companiesGroup", "projectsGroup"])
        #expect(model.notesWikiTree.map(\.title) == ["Все заметки", "Без привязки", "Другие папки Notes", "Заказчики и контрагенты", "Проекты"])

        // Все заметки: без дублей.
        let all = model.wikiNode(for: "all")
        #expect(all?.noteCount == 11)
        #expect(all?.totalCount == 11)
        #expect(model.notes(in: snapshot.roots[0]).count == 11)
        #expect(Set(model.notes(in: snapshot.roots[0]).map(\.id)) == Set(notes.map(\.id)))

        // Без привязки: корень «Avedo» и ручная папка под ним.
        let unlinked = model.wikiNode(for: "unlinked")
        #expect(unlinked?.noteCount == 2)
        #expect(Set(snapshot.unlinkedNoteIDs) == ["n-root", "n-manual-root"])
        #expect(Set(model.notes(in: snapshot.roots[1]).map(\.id)) == ["n-root", "n-manual-root"])

        // Другие папки Notes: личная папка вне корня с вложенной.
        let otherFolders = model.wikiNode(for: "otherFolders")
        #expect(otherFolders?.totalCount == 2)
        #expect(otherFolders?.children.map(\.title) == ["Заметки"])
        let personal = otherFolders?.children.first
        #expect(personal?.kind == .otherFolder)
        #expect(personal?.folderID == "f-personal")
        #expect(personal?.noteCount == 1)
        #expect(personal?.totalCount == 2)
        #expect(Set(model.notes(in: snapshot.roots[2]).map(\.id)) == ["n-personal", "n-personal-sub"])

        // Заказчики и контрагенты.
        let companiesGroup = model.wikiNode(for: "companiesGroup")
        #expect(companiesGroup?.children.map(\.title) == ["АО «Заказчик»", "ООО «Вендор»", "Договоры без заказчика"])
        let company = model.wikiNode(for: "company:c1")
        #expect(company?.kind == .company)
        #expect(company?.entityKind == "company")
        #expect(company?.entityID == "c1")
        #expect(company?.folderID == "f-c1")
        #expect(company?.noteCount == 1)
        #expect(company?.totalCount == 5)
        let contractsGroup = company?.children.first
        #expect(contractsGroup?.kind == .contractsGroup)
        #expect(contractsGroup?.title == "Договоры")
        #expect(contractsGroup?.children.map(\.id) == ["contract:d1"])

        // Договор: дочерние узлы по видам в утверждённом порядке.
        let contract = model.wikiNode(for: "contract:d1")
        #expect(contract?.title == "Договор D-1")
        #expect(contract?.kind == .contract)
        #expect(contract?.folderID == "f-d1")
        #expect(contract?.noteCount == 1)
        #expect(contract?.totalCount == 3)
        let childGroups = contract?.children ?? []
        #expect(childGroups.count == 4)
        #expect(childGroups.map(\.title) == ["Доп. соглашения", "Приложения", "Эпики", "Работы"])
        #expect(childGroups[0].kind == .childGroup(.amendment))
        #expect(childGroups[1].kind == .childGroup(.appendix))
        #expect(childGroups[2].kind == .childGroup(.epic))
        #expect(childGroups[3].kind == .childGroup(.work))
        #expect(childGroups[1].children.map(\.id) == ["contractChild:d1-app"])
        #expect(childGroups[1].children.first?.kind == .contractChild)
        #expect(childGroups[1].children.first?.entityKind == "contractNode")
        #expect(childGroups[1].children.first?.folderID == "f-d1-app1")
        #expect(childGroups[1].children.first?.noteCount == 1)
        #expect(childGroups[1].totalCount == 1)

        // Вложенные дети эпика — рекурсивно в свои группы.
        let epic = model.wikiNode(for: "contractChild:d1-ep")
        #expect(epic?.noteCount == 0)
        #expect(epic?.totalCount == 1)
        #expect(epic?.children.map(\.title) == ["Приложения"])
        let nestedAppendix = model.wikiNode(for: "contractChild:d1-ep-app")
        #expect(nestedAppendix?.noteCount == 1)
        #expect(nestedAppendix?.folderID == "f-ep1-app1")

        // Пустой договор второй компании — без групп детей.
        let contract2 = model.wikiNode(for: "contract:d2")
        #expect(contract2 != nil)
        #expect(contract2?.children.isEmpty == true)
        #expect(contract2?.noteCount == 0)
        #expect(contract2?.totalCount == 0)

        // Договоры без заказчика (пустой и неизвестный companyID).
        let orphanGroup = model.wikiNode(for: "contractsWithoutCompany")
        #expect(orphanGroup?.kind == .orphanContractsGroup)
        #expect(orphanGroup?.title == "Договоры без заказчика")
        #expect(orphanGroup?.children.map(\.id) == ["contract:d3", "contract:d4"])

        // Проекты: project и вложенные epic, feature/task не берутся.
        let projects = model.wikiNode(for: "projectsGroup")
        #expect(projects?.children.map(\.id) == ["tree:p1", "tree:p2"])
        let project = model.wikiNode(for: "tree:p1")
        #expect(project?.kind == .project)
        #expect(project?.entityKind == "treeNode")
        #expect(project?.folderID == "f-p1")
        #expect(project?.noteCount == 1)
        #expect(project?.totalCount == 2)
        #expect(project?.children.map(\.id) == ["tree:p1-e1"])
        let treeEpic = model.wikiNode(for: "tree:p1-e1")
        #expect(treeEpic?.kind == .treeNode(.epic))
        #expect(treeEpic?.noteCount == 1)
        #expect(treeEpic?.totalCount == 1)
        #expect(treeEpic?.children.map(\.id) == ["tree:p1-e1-e2"])
        #expect(model.wikiNode(for: "tree:p1-e1-f1") == nil)
        #expect(model.wikiNode(for: "tree:p1-e1-f1-t1") == nil)
        #expect(model.wikiNode(for: "tree:p2")?.children.isEmpty == true)

        // Списки заметок по узлам и счётчики.
        #expect(model.notes(in: model.wikiNode(for: "contractChild:d1-app")!).map(\.id) == ["n-d1-app"])
        #expect(Set(model.notes(in: company!).map(\.id)) == ["n-c1", "n-d1", "n-d1-app", "n-nested", "n-ep-app"])
        #expect(model.notesCount(for: company!) == 5)
        #expect(model.notesCount(for: model.wikiNode(for: "contractChild:d1-ep-app")!) == 1)
        #expect(model.notes(in: model.wikiNode(for: "projectsGroup")!).map(\.id) == ["n-ep", "n-project"])

        // Единый счётчик поддерева: totalCount и число заметок узла совпадают для каждого узла.
        for node in snapshot.nodes.values {
            #expect(node.totalCount == model.notes(in: node).count)
            #expect(model.notesCount(for: node) == node.totalCount)
        }

        // Путь папок до приложения договора.
        let path = snapshot.folderPath(for: "contractChild:d1-app")
        #expect(path?.map(\.name) == [
            "Заказчики и контрагенты",
            "АО «Заказчик»",
            "Договоры",
            "Договор D-1",
            "Приложения",
            "Приложение № 1",
        ])
        #expect(path?.map(\.entityKind) == [nil, "company", nil, "contract", nil, "contractNode"])
        #expect(path?.map(\.parentEntityKey) == [nil, nil, nil, "company:c1", nil, "contract:d1"])
        #expect(snapshot.folderPath(for: "all") == nil)
        #expect(snapshot.folderPath(for: "tree:p1-e1")?.map(\.name) == ["Проекты", "Проект 1", "Эпик дерева"])
        #expect(snapshot.folderPath(for: "contract:d3")?.map(\.name) == ["Заказчики и контрагенты", "Договоры без заказчика", "Договор без компании"])
    }

    @Test func treeWithoutRootMappingPutsPersonalFoldersIntoOtherFolders() {
        let personal = folder("f-personal", "Заметки")
        let (model, _, _) = openWiki(
            companies: [],
            contracts: [],
            folders: [personal],
            notes: [note("n1", "Личная", in: personal)]
        )
        let snapshot = model.notesWikiSnapshot
        #expect(snapshot.unlinkedNoteIDs.isEmpty)
        let other = model.wikiNode(for: "otherFolders")
        #expect(other?.children.map(\.title) == ["Заметки"])
        #expect(other?.totalCount == 1)
        #expect(model.wikiNode(for: "companiesGroup")?.children.isEmpty == true)
        #expect(model.wikiNode(for: "projectsGroup")?.children.isEmpty == true)
        #expect(snapshot.roots[0].totalCount == 1)
        #expect(model.notes(in: snapshot.roots[0]).map(\.id) == ["n1"])
    }

    @Test func inactiveMappingEntryNotesBecomeUnlinked() {
        let folders = [
            folder("f-root", "Avedo"),
            folder("f-gone", "Удалённая компания", parent: "f-root"),
        ]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "gone", folderID: "f-gone", name: "Удалённая компания", parentID: "f-root"))
        let (model, _, _) = openWiki(
            companies: [Company(id: "c1", name: "Живая", kind: .customer)],
            contracts: [],
            folders: folders,
            notes: [note("n-gone", "Заметка удалённой компании", in: folders[1])],
            map: map
        )
        let snapshot = model.notesWikiSnapshot
        #expect(model.wikiNode(for: "company:gone") == nil)
        #expect(snapshot.unlinkedNoteIDs == ["n-gone"])
        #expect(model.wikiNode(for: "unlinked")?.noteCount == 1)
        #expect(model.notes(in: model.wikiNode(for: "company:c1")!).isEmpty)
    }

    @Test func treeCacheReusesSnapshotAndInvalidatesOnChanges() {
        let fixture = TreeFixture()
        let personal = folder("f-personal", "Заметки")
        let (model, _, _) = openWiki(
            companies: fixture.companies,
            contracts: fixture.contracts,
            tree: fixture.tree,
            folders: [personal],
            notes: [note("n1", "Личная", in: personal)]
        )
        _ = model.notesWikiTree
        let builds = model.notesWikiBuilds
        #expect(builds == 1)
        _ = model.notesWikiTree
        _ = model.wikiNode(for: "all")
        _ = model.notesCount(for: model.wikiNode(for: "companiesGroup")!)
        #expect(model.notesWikiBuilds == builds)

        model.companies.append(Company(id: "c3", name: "Новая", kind: .customer))
        _ = model.notesWikiTree
        #expect(model.notesWikiBuilds == builds + 1)
        #expect(model.wikiNode(for: "company:c3") != nil)

        var map = model.notesFolderMap
        map.upsert(entry("company", "c3", folderID: "f-c3", name: "Новая"))
        model.notesFolderMap = map
        _ = model.notesWikiTree
        #expect(model.notesWikiBuilds == builds + 2)
        #expect(model.wikiNode(for: "company:c3")?.folderID == "f-c3")
    }

    // MARK: - Ленивое создание и создание заметки в сущности

    private func simpleModel() -> ([Company], [ContractNode]) {
        let companies = [Company(id: "c1", name: "АО «Заказчик»", kind: .customer)]
        let contracts = [
            ContractNode(id: "d1", kind: .contract, title: "Договор D-1", companyID: "c1", children: [
                ContractNode(id: "d1-app", kind: .appendix, title: "Приложение № 1"),
                ContractNode(id: "d1-am", kind: .amendment, title: "ДС № 1"),
            ]),
        ]
        return (companies, contracts)
    }

    @Test func createNoteInEntityEnsuresFolderChainAndPersistsMapping() throws {
        let (companies, contracts) = simpleModel()
        let personal = folder("f-personal", "Заметки")
        let (model, gate, foldersURL) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: [personal]
        )
        let target = try #require(model.wikiNode(for: "contractChild:d1-app"))
        var completed: DeskNoteSummary?
        model.createNote(in: target, title: "  Прил  ", body: "a < b\nстрока") { completed = $0 }

        #expect(gate.ensureCalls.map(\.name) == [
            "Avedo",
            "Заказчики и контрагенты",
            "АО «Заказчик»",
            "Договоры",
            "Договор D-1",
            "Приложения",
            "Приложение № 1",
        ])
        #expect(gate.ensureCalls.map(\.parentID) == ["", "f-auto-1", "f-auto-2", "f-auto-3", "f-auto-4", "f-auto-5", "f-auto-6"])
        #expect(gate.ensureCalls.allSatisfy { $0.account == "iCloud" })
        #expect(gate.ensureCalls.count == 7)

        #expect(gate.created.count == 1)
        #expect(gate.created.first?.folderID == "f-auto-7")
        #expect(gate.created.first?.title == "Прил")
        #expect(gate.created.first?.html.contains("&lt;") == true)
        #expect(completed?.id == "n-new-1")
        #expect(completed?.folderID == "f-auto-7")
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesSelectedID == "n-new-1")
        #expect(model.notesNote?.id == "n-new-1")
        #expect(model.notesNote?.plaintext == "a < b\nстрока")

        // Маппинг: корень и записи сущностей с правильными родителями.
        let map = model.notesFolderMap
        #expect(map.root == NotesFolderRoot(account: "iCloud", folderID: "f-auto-1", name: "Avedo"))
        #expect(Set(map.entries.keys) == ["company:c1", "contract:d1", "contractNode:d1-app"])
        let companyEntry = try #require(map.entry(entityKind: "company", entityID: "c1"))
        #expect(companyEntry.folderID == "f-auto-3")
        #expect(companyEntry.name == "АО «Заказчик»")
        #expect(companyEntry.parentEntityKey == nil)
        #expect(companyEntry.parentID == "f-auto-2")
        let contractEntry = try #require(map.entry(entityKind: "contract", entityID: "d1"))
        #expect(contractEntry.folderID == "f-auto-5")
        #expect(contractEntry.parentEntityKey == "company:c1")
        #expect(contractEntry.parentID == "f-auto-4")
        let childEntry = try #require(map.entry(entityKind: "contractNode", entityID: "d1-app"))
        #expect(childEntry.folderID == "f-auto-7")
        #expect(childEntry.name == "Приложение № 1")
        #expect(childEntry.parentEntityKey == "contract:d1")
        #expect(childEntry.parentID == "f-auto-6")
        let saved = NotesFolderMap.load(from: foldersURL)
        #expect(saved == map)

        // Личная папка не тронута, дублей папок нет.
        #expect(gate.folders.contains(where: { $0.id == "f-personal" && $0.name == "Заметки" }))
        #expect(gate.folders.count == 8)

        // Дерево и списки обновились.
        let updated = try #require(model.wikiNode(for: "contractChild:d1-app"))
        #expect(updated.folderID == "f-auto-7")
        #expect(model.notes(in: updated).map(\.id) == ["n-new-1"])
        #expect(model.notesCount(for: updated) == 1)
        #expect(model.wikiNode(for: "contract:d1")?.totalCount == 1)
        #expect(model.wikiNode(for: "company:c1")?.totalCount == 1)

        // Повторное создание: папки не пересоздаются, ensureFolder не вызывается.
        var second: DeskNoteSummary?
        model.createNote(in: updated, title: "Вторая", body: "Текст") { second = $0 }
        #expect(gate.ensureCalls.count == 7)
        #expect(gate.created.count == 2)
        #expect(gate.created.last?.folderID == "f-auto-7")
        #expect(gate.folders.count == 8)
        #expect(model.notesFolderMap.entries.count == 3)
        #expect(second?.folderID == "f-auto-7")
        #expect(model.notesCount(for: updated) == 2)
    }

    @Test func createNoteInSiblingReusesExistingChainFolders() throws {
        let (companies, contracts) = simpleModel()
        let (model, gate, _) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: [folder("f-personal", "Заметки")]
        )
        let appendix = try #require(model.wikiNode(for: "contractChild:d1-app"))
        let amendment = try #require(model.wikiNode(for: "contractChild:d1-am"))
        model.createNote(in: appendix, title: "Прил", body: "Текст")
        #expect(gate.ensureCalls.count == 7)

        var completed: DeskNoteSummary?
        model.createNote(in: amendment, title: "ДС", body: "Текст") { completed = $0 }
        // Группы по пути и новая ветка «Доп. соглашения»; существующие сущности не пересоздаются.
        #expect(gate.ensureCalls.count == 11)
        #expect(gate.ensureCalls.suffix(4).map(\.name) == [
            "Заказчики и контрагенты",
            "Договоры",
            "Доп. соглашения",
            "ДС № 1",
        ])
        #expect(gate.folders.filter { $0.name == "Договоры" }.count == 1)
        #expect(gate.folders.filter { $0.name == "Приложения" }.count == 1)
        #expect(gate.folders.filter { $0.name == "Доп. соглашения" }.count == 1)
        #expect(gate.folders.filter { $0.name == "ДС № 1" }.count == 1)
        #expect(gate.folders.count == 10)
        #expect(model.notesFolderMap.entries.count == 4)
        #expect(completed?.folderID == model.notesFolderMap.entry(entityKind: "contractNode", entityID: "d1-am")?.folderID)
        let contract = try #require(model.wikiNode(for: "contract:d1"))
        #expect(model.notes(in: contract).count == 2)
    }

    @Test func createNoteErrorsSetNoticeAndKeepMappingIntact() throws {
        let (companies, contracts) = simpleModel()
        let (model, gate, foldersURL) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: [folder("f-personal", "Заметки")]
        )
        let target = try #require(model.wikiNode(for: "contractChild:d1-app"))

        var completed: DeskNoteSummary?
        model.createNote(in: target, title: "   ", body: "Текст") { completed = $0 }
        #expect(completed == nil)
        #expect(gate.ensureCalls.isEmpty)
        #expect(model.notesNoteNotice == "Впишите заголовок заметки.")

        let group = try #require(model.wikiNode(for: "companiesGroup"))
        model.createNote(in: group, title: "Заметка", body: "Текст") { completed = $0 }
        #expect(completed == nil)
        #expect(gate.ensureCalls.isEmpty)
        #expect(model.notesNoteNotice == "Выберите папку или сущность.")

        gate.failEnsure = true
        model.createNote(in: target, title: "Прил", body: "Текст") { completed = $0 }
        #expect(completed == nil)
        #expect(model.notesNoteNotice?.contains("Не удалось подготовить папку") == true)
        #expect(gate.created.isEmpty)
        #expect(model.notesFolderMap.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: foldersURL.path))
        gate.failEnsure = false

        gate.failCreate = true
        model.createNote(in: target, title: "Прил", body: "Текст") { completed = $0 }
        #expect(completed == nil)
        #expect(model.notesNoteNotice == "Не удалось создать заметку — попробуйте ещё раз.")
        #expect(gate.created.count == 1)
        #expect(model.notesPicture?.notes.isEmpty == true)
        #expect(model.notesFolderMap.entries.count == 3)
        #expect(NotesFolderMap.load(from: foldersURL) == model.notesFolderMap)
    }

    @Test func createNoteInOtherFolderUsesItsFolderDirectly() throws {
        let personal = folder("f-personal", "Заметки")
        let (model, gate, _) = openWiki(
            companies: [],
            contracts: [],
            folders: [personal]
        )
        let other = try #require(model.wikiNode(for: "otherFolder:f-personal"))
        var completed: DeskNoteSummary?
        model.createNote(in: other, title: "Личная", body: "Текст") { completed = $0 }
        #expect(gate.ensureCalls.isEmpty)
        #expect(gate.created.count == 1)
        #expect(gate.created.first?.folderID == "f-personal")
        #expect(completed?.folderID == "f-personal")
        #expect(model.notes(in: other).map(\.id) == ["n-new-1"])
    }

    @Test func oldStoreWithoutEnsureFolderFailsGracefully() throws {
        let (companies, contracts) = simpleModel()
        let model = DeskModel.sample()
        model.notesIndexFileURL = temporaryFile("notes-index.json")
        model.notesFoldersFileURL = temporaryFile("notes-folders.json")
        model.companies = companies
        model.contracts = contracts
        let gate = OldStyleNotes()
        let personal = folder("f-personal", "Заметки")
        gate.folders = [personal]
        model.use(gate)
        model.show(section: .notes)
        let target = try #require(model.wikiNode(for: "contractChild:d1-app"))
        var completed: DeskNoteSummary?
        model.createNote(in: target, title: "Прил", body: "Текст") { completed = $0 }
        #expect(completed == nil)
        #expect(gate.created.isEmpty)
        #expect(model.notesNoteNotice?.contains("Не удалось подготовить папку") == true)
    }

    // MARK: - Перемещение в сущность

    @Test func moveNoteToEntityEnsuresFolderAndMoves() throws {
        let (companies, contracts) = simpleModel()
        let personal = folder("f-personal", "Заметки")
        let existing = note("n1", "Личная", in: personal)
        let (model, gate, _) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: [personal],
            notes: [existing]
        )
        model.openNote("n1")
        let target = try #require(model.wikiNode(for: "contractChild:d1-app"))
        var completed: Bool?
        model.moveNote(id: "n1", to: target) { completed = $0 }
        #expect(completed == true)
        #expect(gate.ensureCalls.count == 7)
        #expect(gate.moves.count == 1)
        #expect(gate.moves.first?.id == "n1")
        #expect(gate.moves.first?.folderID == "f-auto-7")
        #expect(model.notesNoteNotice == nil)
        #expect(model.notesPicture?.notes.first?.folderID == "f-auto-7")
        #expect(model.notesPicture?.notes.first?.folderName == "Приложение № 1")
        #expect(model.notesNote?.summary?.folderID == "f-auto-7")
        #expect(model.notesIndexEntries["n1"]?.folderID == "f-auto-7")
        #expect(model.notesIndexEntries["n1"]?.folderName == "Приложение № 1")
        #expect(model.notesSelectedID == "n1")
        let updated = try #require(model.wikiNode(for: "contractChild:d1-app"))
        #expect(model.notes(in: updated).map(\.id) == ["n1"])
        #expect(model.notesCount(for: updated) == 1)
    }

    @Test func moveNoteFailuresKeepDataAndMapping() throws {
        let (companies, contracts) = simpleModel()
        let personal = folder("f-personal", "Заметки")
        let (model, gate, foldersURL) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: [personal],
            notes: [note("n1", "Личная", in: personal)]
        )
        let target = try #require(model.wikiNode(for: "contractChild:d1-app"))
        gate.failMove = true
        var completed: Bool?
        model.moveNote(id: "n1", to: target) { completed = $0 }
        #expect(completed == false)
        #expect(model.notesNoteNotice == "Не удалось переместить заметку — попробуйте ещё раз.")
        #expect(gate.moves.count == 1)
        #expect(model.notesPicture?.notes.first?.folderID == "f-personal")
        #expect(model.notesIndexEntries["n1"] == nil)
        #expect(NotesFolderMap.load(from: foldersURL) == model.notesFolderMap)

        // Ошибка ensure до создания папки: запись маппинга не меняется.
        let folders = [folder("f-root", "Avedo"), folder("f-c1", "АО «Заказчик»", parent: "f-root")]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-c1", name: "АО «Заказчик»", parentID: "f-root"))
        let (model2, gate2, url2) = openWiki(
            companies: companies,
            contracts: contracts,
            folders: folders + [personal],
            notes: [note("n1", "Личная", in: personal)],
            map: map
        )
        let contract = try #require(model2.wikiNode(for: "contract:d1"))
        gate2.failEnsure = true
        var completed2: Bool?
        model2.moveNote(id: "n1", to: contract) { completed2 = $0 }
        #expect(completed2 == false)
        #expect(model2.notesNoteNotice?.contains("Не удалось подготовить папку") == true)
        #expect(gate2.moves.isEmpty)
        #expect(gate2.ensureCalls.count == 1)
        #expect(gate2.ensureCalls.first?.name == "Заказчики и контрагенты")
        #expect(model2.notesFolderMap == map)
        #expect(NotesFolderMap.load(from: url2) == map)
        #expect(model2.notesPicture?.notes.first?.folderID == "f-personal")
    }

    // MARK: - Переименование и пересоздание папок

    @Test func entityRenameTriggersRenameFolderAndUpdatesMapping() throws {
        let folders = [
            folder("f-root", "Avedo"),
            folder("f-c1", "Старое имя", parent: "g-companies"),
            folder("g-companies", "Заказчики и контрагенты", parent: "f-root"),
        ]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-c1", name: "Старое имя", parentID: "g-companies"))
        let companies = [Company(id: "c1", name: "Новое / имя", kind: .customer)]
        let (model, gate, url) = openWiki(
            companies: companies,
            contracts: [],
            folders: folders,
            map: map
        )
        let company = try #require(model.wikiNode(for: "company:c1"))
        var folderID: String?
        model.ensureFolder(for: company) { folderID = $0 }
        #expect(folderID == "f-c1")
        #expect(gate.renameCalls.count == 1)
        #expect(gate.renameCalls.first?.id == "f-c1")
        #expect(gate.renameCalls.first?.name == "Новое - имя")
        #expect(gate.ensureCalls.isEmpty)
        #expect(model.notesFolderMap.entry(entityKind: "company", entityID: "c1")?.name == "Новое - имя")
        #expect(model.notesPicture?.folders.first(where: { $0.id == "f-c1" })?.name == "Новое - имя")
        #expect(NotesFolderMap.load(from: url) == model.notesFolderMap)

        // Имя папки в Notes разошлось с сущностью — переименовываем обратно.
        var picture = try #require(model.notesPicture)
        let index = try #require(picture.folders.firstIndex(where: { $0.id == "f-c1" }))
        picture.folders[index].name = "Чужое имя из Notes"
        model.notesLink = .connected(picture)
        var secondID: String?
        model.ensureFolder(for: try #require(model.wikiNode(for: "company:c1"))) { secondID = $0 }
        #expect(secondID == "f-c1")
        #expect(gate.renameCalls.count == 2)
        #expect(gate.renameCalls.last?.name == "Новое - имя")
        #expect(model.notesPicture?.folders.first(where: { $0.id == "f-c1" })?.name == "Новое - имя")
    }

    @Test func renameFailureKeepsMappingUntouched() throws {
        let folders = [
            folder("f-root", "Avedo"),
            folder("g-companies", "Заказчики и контрагенты", parent: "f-root"),
            folder("f-c1", "Старое имя", parent: "g-companies"),
        ]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-c1", name: "Старое имя", parentID: "g-companies"))
        let (model, gate, url) = openWiki(
            companies: [Company(id: "c1", name: "Новое имя", kind: .customer)],
            contracts: [],
            folders: folders,
            map: map
        )
        gate.failRename = true
        var folderID: String?
        model.ensureFolder(for: try #require(model.wikiNode(for: "company:c1"))) { folderID = $0 }
        #expect(folderID == nil)
        #expect(gate.renameCalls.count == 1)
        #expect(model.notesFolderMap == map)
        #expect(NotesFolderMap.load(from: url) == map)
        #expect(model.notesPicture?.folders.first(where: { $0.id == "f-c1" })?.name == "Старое имя")
    }

    @Test func deletedFolderIsRecreatedOnEnsure() throws {
        let folders = [
            folder("f-root", "Avedo"),
            folder("f-personal", "Заметки"),
        ]
        var map = NotesFolderMap()
        map.root = NotesFolderRoot(account: "iCloud", folderID: "f-root", name: "Avedo")
        map.upsert(entry("company", "c1", folderID: "f-missing", name: "Компания", parentID: "g-companies"))
        let (model, gate, url) = openWiki(
            companies: [Company(id: "c1", name: "Компания", kind: .customer)],
            contracts: [],
            folders: folders,
            map: map
        )
        var folderID: String?
        model.ensureFolder(for: try #require(model.wikiNode(for: "company:c1"))) { folderID = $0 }
        #expect(folderID == "f-auto-2")
        #expect(gate.ensureCalls.map(\.name) == ["Заказчики и контрагенты", "Компания"])
        #expect(gate.ensureCalls.map(\.parentID) == ["f-root", "f-auto-1"])
        #expect(model.notesFolderMap.root?.folderID == "f-root")
        let updatedEntry = try #require(model.notesFolderMap.entry(entityKind: "company", entityID: "c1"))
        #expect(updatedEntry.folderID == "f-auto-2")
        #expect(updatedEntry.parentID == "f-auto-1")
        #expect(NotesFolderMap.load(from: url) == model.notesFolderMap)
        #expect(model.notesPicture?.folders.contains(where: { $0.id == "f-auto-2" }) == true)
    }

    // MARK: - JXA и протокол

    @Test func scriptSourceAndPayloadsForWikiFolders() throws {
        let payload = NotesScript.ensureFolderPayload(account: "iCloud", parentID: "f1", name: "Компания")
        let object = try #require(try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
        #expect(object["account"] as? String == "iCloud")
        #expect(object["parentID"] as? String == "f1")
        #expect(object["name"] as? String == "Компания")
        let topPayload = NotesScript.ensureFolderPayload(account: nil, parentID: nil, name: "Avedo")
        let topObject = try #require(try JSONSerialization.jsonObject(with: Data(topPayload.utf8)) as? [String: Any])
        #expect(topObject["account"] as? String == "")
        #expect(topObject["parentID"] as? String == "")

        let rename = NotesScript.renameFolderPayload(id: "f1", name: "Новое имя")
        let renameObject = try #require(try JSONSerialization.jsonObject(with: Data(rename.utf8)) as? [String: Any])
        #expect(renameObject["id"] as? String == "f1")
        #expect(renameObject["name"] as? String == "Новое имя")

        let source = NotesScript.source
        for token in [
            "'ensureFolder'", "'renameFolder'",
            "ensureFolderOp", "renameFolderOp",
            "findChildFolderByName", "findFolder",
            "new: 'folder'", "Notes.Folder({ name: name })", "setFolderName",
        ] {
            #expect(source.contains(token))
        }
    }
}
