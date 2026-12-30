import AvedoCore
import Foundation

public struct AvedoDataError: Error, Equatable, CustomStringConvertible {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

public final class FileAvedoStore: AvedoStoring, StoreDirectoryProviding {
    public let directory: URL
    public var agentWorkingDirectory: String? { directory.deletingLastPathComponent().path }
    private var decisionNotes: [String: String] = [:]
    private var writtenBytes: [String: Data] = [:]
    /// Дерево, прочитанное из `tree.json`: неизменённый файл не перезаписывается.
    private var loadedTree: [TreeNode]?
    /// Счётчик чтений файлов при load() — для проверки, что каталог не читается дважды.
    private(set) var fileReads = 0

    public init(directory: URL) {
        self.directory = directory
    }

    /// Файл пишет локальная установка. В нём абсолютный путь каталога хранилища.
    public static var installedStorePointer: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base.appendingPathComponent("Avedo/store-path")
    }

    /// Хранилище по умолчанию для любого пользователя:
    /// `~/Library/Application Support/Avedo/Store`.
    public static var defaultStoreDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
                .appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("Store", isDirectory: true)
    }

    /// Создаёт недостающие файлы и папки минимального пустого стола,
    /// не перезаписывая уже существующие. Возвращает true, если что-то создано.
    @discardableResult
    public static func bootstrapEmptyStore(at directory: URL) throws -> Bool {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        try manager.createDirectory(
            at: directory.appendingPathComponent("tasks", isDirectory: true),
            withIntermediateDirectories: true
        )
        try manager.createDirectory(
            at: directory.appendingPathComponent("decisions", isDirectory: true),
            withIntermediateDirectories: true
        )
        let emptySettings = """
        {
          "expanded" : [],
          "section" : "today",
          "showClosed" : false,
          "showManage" : true,
          "showProject" : true,
          "taskLayout" : "board"
        }

        """
        let emptyTree = """
        {
          "nodes" : []
        }

        """
        let files: [(name: String, text: String)] = [
            ("settings.json", emptySettings),
            ("tree.json", emptyTree),
            ("people.json", "[]\n"),
            ("companies.json", "[]\n"),
            ("contracts.json", "[]\n"),
        ]
        var created = false
        for file in files {
            let url = directory.appendingPathComponent(file.name)
            guard !manager.fileExists(atPath: url.path) else { continue }
            try JSONFile.writeAtomically(Data(file.text.utf8), to: url)
            created = true
        }
        return created
    }

    public static func resolve(
        arguments: [String],
        executable: URL,
        pointer: URL? = nil,
        defaultStore: URL? = nil
    ) -> URL? {
        if let index = arguments.firstIndex(of: "--store"), index + 1 < arguments.count {
            let directory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
            let marker = directory.appendingPathComponent("settings.json")
            if !FileManager.default.fileExists(atPath: marker.path) {
                guard (try? bootstrapEmptyStore(at: directory)) != nil else { return nil }
            }
            return directory
        }
        var folder = executable.deletingLastPathComponent()
        for _ in 0 ..< 8 {
            let marker = folder.appendingPathComponent("data/settings.json")
            if FileManager.default.fileExists(atPath: marker.path) {
                return folder.appendingPathComponent("data", isDirectory: true)
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path { break }
            folder = parent
        }
        if let installed = installedDirectory(pointer ?? installedStorePointer) {
            return installed
        }
        let directory = defaultStore ?? defaultStoreDirectory
        guard (try? bootstrapEmptyStore(at: directory)) != nil else { return nil }
        return directory
    }

    private static func installedDirectory(_ pointer: URL) -> URL? {
        guard let text = try? String(contentsOf: pointer, encoding: .utf8) else { return nil }
        let path = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else { return nil }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        let marker = directory.appendingPathComponent("settings.json")
        guard FileManager.default.fileExists(atPath: marker.path) else { return nil }
        return directory
    }

    public func load() throws -> AvedoSnapshot {
        writtenBytes.removeAll()
        decisionNotes = [:]
        fileReads = 0
        let settings = try readSettings()
        let tree = try readTree()
        loadedTree = tree
        let cards = try readCards()
        let people = try readPeople()
        let companies = try readCompanies()
        let contracts = try readContracts(companies: companies, people: people)
        let loadedDecisions = try readDecisions()
        decisionNotes = loadedDecisions.notes
        return AvedoSnapshot(
            cards: cards,
            decisions: loadedDecisions.decisions,
            answers: loadedDecisions.answers,
            tree: tree,
            settings: settings,
            people: people,
            companies: companies,
            contracts: contracts
        )
    }

    public func save(_ snapshot: AvedoSnapshot) throws {
        // Сначала проверяем и готовим все данные. Ошибка проверки или кодирования
        // не должна оставить на диске половину нового снимка.
        var writes: [PlannedWrite] = []
        var taskNames: Set<String> = []
        for (index, card) in snapshot.cards.enumerated() {
            let name = try fileName(card.id)
            guard taskNames.insert(name).inserted else {
                throw AvedoDataError("tasks: повтор \(card.id)")
            }
            writes.append(PlannedWrite(
                url: tasksURL.appendingPathComponent(name),
                data: Data(taskMarkdown(card, order: index).utf8)
            ))
        }
        var decisionNames: Set<String> = []
        for (index, decision) in snapshot.decisions.enumerated() {
            let name = try fileName(decision.id)
            guard decisionNames.insert(name).inserted else {
                throw AvedoDataError("decisions: повтор \(decision.id)")
            }
            let answer = snapshot.answers[decision.id] ?? ""
            writes.append(PlannedWrite(
                url: decisionsURL.appendingPathComponent(name),
                data: Data(decisionMarkdown(
                    decision,
                    order: index,
                    answer: answer,
                    note: decisionNotes[decision.id]
                ).utf8)
            ))
        }
        writes.append(try plannedJSON(settingsFile(snapshot.settings), name: "settings.json"))
        if snapshot.tree != loadedTree {
            writes.append(try plannedJSON(TreeFile(nodes: snapshot.tree.map(treeFile)), name: "tree.json"))
        }
        writes.append(try plannedJSON(snapshot.people, name: "people.json"))
        writes.append(try plannedJSON(snapshot.companies, name: "companies.json"))
        writes.append(try plannedJSON(snapshot.contracts, name: "contracts.json"))

        try createFolder(tasksURL, label: "tasks")
        try createFolder(decisionsURL, label: "decisions")
        for item in writes {
            try write(item.data, to: item.url)
        }
        try removeStaleMarkdown(in: tasksURL, keep: taskNames)
        try removeStaleMarkdown(in: decisionsURL, keep: decisionNames)
    }

    /// Конфигурация отчётов живёт в отдельном файле `analytics.json`.
    /// Битый или отсутствующий файл даёт пустую конфигурацию.
    public func loadAnalytics() -> AnalyticsFile {
        AnalyticsStore(directory: directory).load()
    }

    /// Пишет только `analytics.json`: карточки, решения, справочники и
    /// настройки не пересобираются.
    public func saveAnalytics(_ file: AnalyticsFile) throws {
        try AnalyticsStore(directory: directory).save(file)
    }

    /// Записывает только settings.json (навигация и переключатели вида).
    /// Остальные файлы не пересобираются и не трогаются.
    public func saveSettings(_ settings: AvedoSettings) throws {
        let item = try plannedJSON(settingsFile(settings), name: "settings.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw AvedoDataError("не записан settings.json")
        }
        try write(item.data, to: item.url)
    }

    private struct PlannedWrite {
        let url: URL
        let data: Data
    }

    private func createFolder(_ url: URL, label: String) throws {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw AvedoDataError("не создана папка \(label)")
        }
    }

    private func plannedJSON<T: Encodable>(_ value: T, name: String) throws -> PlannedWrite {
        do {
            return PlannedWrite(
                url: directory.appendingPathComponent(name),
                data: try JSONFile.encode(value)
            )
        } catch {
            throw AvedoDataError("не записан \(name)")
        }
    }

    private var tasksURL: URL { directory.appendingPathComponent("tasks", isDirectory: true) }
    private var decisionsURL: URL { directory.appendingPathComponent("decisions", isDirectory: true) }

    private func readSettings() throws -> AvedoSettings {
        let file: SettingsFile = try readJSON("settings.json")
        guard let section = Section(rawValue: file.section) else {
            throw AvedoDataError("settings.json: неизвестный раздел \(file.section)")
        }
        guard let layout = TaskLayout(rawValue: file.taskLayout) else {
            throw AvedoDataError("settings.json: неизвестный вид \(file.taskLayout)")
        }
        if let cardID = file.cardID {
            try validateID(cardID, file: "settings.json")
        }
        return AvedoSettings(
            showManage: file.showManage,
            showProject: file.showProject,
            showClosed: file.showClosed,
            place: Place(section: section, taskLayout: layout, cardID: file.cardID),
            expanded: Set(file.expanded),
            commands: (file.commands ?? []).map { command in
                AgentCommand(
                    id: command.id,
                    title: command.title,
                    executable: command.executable,
                    arguments: command.arguments,
                    oneShotFlags: command.oneShotFlags ?? []
                )
            },
            embedding: try embeddingChoice(file),
            mailAccountOrder: file.mailAccountOrder ?? [],
            mailMailboxOrder: file.mailMailboxOrder ?? [],
            mailCollapsedAccounts: file.mailCollapsedAccounts ?? [],
            mailFavoriteMailboxes: file.mailFavoriteMailboxes ?? [],
            mailBlockedSenders: file.mailBlockedSenders ?? [],
            hiddenSections: Set((file.hiddenSections ?? []).compactMap(Section.init(rawValue:))),
            taskFields: file.taskFields ?? [],
            legacyTreeMigrated: file.legacyTreeMigrated ?? false,
            spotlightEnabled: file.spotlightEnabled ?? false,
            mcpEnabled: file.mcpEnabled ?? false,
            mcpAllowTaskWrites: file.mcpAllowTaskWrites ?? false
        )
    }

    private func embeddingChoice(_ file: SettingsFile) throws -> EmbeddingChoice {
        let provider: EmbeddingProvider
        if let raw = file.embeddingProvider {
            guard let parsed = EmbeddingProvider(rawValue: raw) else {
                throw AvedoDataError("settings.json: неизвестная модель эмбеддингов \(raw)")
            }
            provider = parsed
        } else {
            provider = .api
        }
        return EmbeddingChoice(
            provider: provider,
            name: file.embeddingModel ?? "",
            baseURL: file.embeddingBaseURL ?? ""
        )
    }

    private func readTree() throws -> [TreeNode] {
        let file: TreeFile = try readJSON("tree.json")
        return try file.nodes.map { try treeNode($0, file: "tree.json") }
    }

    private func readOptionalList<T: Decodable>(_ name: String) throws -> [T] {
        let url = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try readData(url, failure: "не прочитан \(name)")
        writtenBytes[url.path] = data
        do {
            return try jsonDecoder.decode([T].self, from: data)
        } catch {
            throw AvedoDataError("\(name): поля не сходятся")
        }
    }

    private func readPeople() throws -> [Person] {
        let people: [Person] = try readOptionalList("people.json")
        var seen: Set<String> = []
        for person in people {
            try validateID(person.id, file: "people.json")
            guard seen.insert(person.id).inserted else {
                throw AvedoDataError("people.json: повтор \(person.id)")
            }
        }
        return people
    }

    private func readCompanies() throws -> [Company] {
        let companies: [Company] = try readOptionalList("companies.json")
        var seen: Set<String> = []
        for company in companies {
            try validateID(company.id, file: "companies.json")
            guard seen.insert(company.id).inserted else {
                throw AvedoDataError("companies.json: повтор \(company.id)")
            }
        }
        return companies
    }

    private func readContracts(companies: [Company], people: [Person]) throws -> [ContractNode] {
        let url = directory.appendingPathComponent("contracts.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let data = try readData(url, failure: "не прочитан contracts.json")
        writtenBytes[url.path] = data
        try validateContractArrayField(
            data,
            key: "artifacts",
            message: "contracts.json: artifacts должны быть списком"
        )
        try validateContractArrayField(
            data,
            key: "participants",
            message: "contracts.json: participants должны быть списком"
        )
        let nodes: [ContractNode]
        do {
            nodes = try jsonDecoder.decode([ContractNode].self, from: data)
        } catch {
            throw AvedoDataError("contracts.json: поля не сходятся")
        }
        var seen: Set<String> = []
        func check(_ node: ContractNode, parentKind: ContractNodeKind?) throws {
            try validateID(node.id, file: "contracts.json")
            guard seen.insert(node.id).inserted else {
                throw AvedoDataError("contracts.json: повтор \(node.id)")
            }
            if let parentKind, !parentKind.childKinds.contains(node.kind) {
                throw AvedoDataError("contracts.json: \(node.id) вложен не по иерархии")
            }
            if parentKind == nil, node.kind != .contract {
                throw AvedoDataError("contracts.json: \(node.id) не договор в корне")
            }
            var seenParticipants = Set<String>()
            for participant in node.participants {
                switch participant.kind {
                case .company:
                    guard companies.contains(where: { $0.id == participant.entityID }) else {
                        throw AvedoDataError("contracts.json: \(node.id) ссылается на неизвестную компанию")
                    }
                case .person:
                    guard people.contains(where: { $0.id == participant.entityID }) else {
                        throw AvedoDataError("contracts.json: \(node.id) ссылается на неизвестный контакт")
                    }
                }
                guard ProjectRole.allowed(for: participant.kind).contains(participant.role) else {
                    throw AvedoDataError("contracts.json: \(node.id) недопустимая роль участника")
                }
                guard seenParticipants.insert(participant.id).inserted else {
                    throw AvedoDataError("contracts.json: \(node.id) повтор участника")
                }
            }
            for child in node.children {
                try check(child, parentKind: node.kind)
            }
        }
        for node in nodes {
            try check(node, parentKind: nil)
        }
        return nodes
    }

    /// Поле узла договора (`artifacts` или `participants`) обязано быть массивом.
    /// Проверка идёт по типизированному дереву JSON до `Codable`-декодирования:
    /// так ошибка указывает конкретное поле, а неизвестные и частичные поля
    /// по-прежнему пропускаются моделями.
    private func validateContractArrayField(_ data: Data, key: String, message: String) throws {
        guard let root = try? jsonDecoder.decode(JSONValue.self, from: data),
              case .array(let rows) = root else { return }
        func check(_ nodes: [JSONValue]) throws {
            for node in nodes {
                guard case .object(let fields) = node else { continue }
                if let raw = fields[key], !raw.isArray {
                    throw AvedoDataError(message)
                }
                if case .array(let children) = fields["children"] {
                    try check(children)
                }
            }
        }
        try check(rows)
    }

    private func readCards() throws -> [WorkCard] {
        let files = try markdownFiles(in: tasksURL, label: "tasks")
        // Чтение файлов параллельно, разбор и проверка — последовательно,
        // чтобы порядок карточек и первая ошибка по имени файла были прежними.
        var raw = [Data?](repeating: nil, count: files.count)
        var failed = [Bool](repeating: false, count: files.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: files.count) { index in
            do {
                let data = try Data(contentsOf: files[index])
                lock.lock()
                raw[index] = data
                lock.unlock()
            } catch {
                lock.lock()
                failed[index] = true
                lock.unlock()
            }
        }
        var ranked: [(order: Int, card: WorkCard)] = []
        ranked.reserveCapacity(files.count)
        var seen: Set<String> = []
        for (index, url) in files.enumerated() {
            fileReads += 1
            guard !failed[index], let data = raw[index] else {
                throw AvedoDataError("не прочитан \(url.lastPathComponent)")
            }
            writtenBytes[url.path] = data
            guard let text = String(data: data, encoding: .utf8) else {
                throw AvedoDataError("не прочитан \(url.lastPathComponent)")
            }
            let parsed = try AvedoMarkdown.parse(text, file: url.lastPathComponent)
            let card = try card(from: parsed, file: url.lastPathComponent)
            let stem = url.deletingPathExtension().lastPathComponent
            if stem != card.id {
                throw AvedoDataError("\(url.lastPathComponent): имя файла и id различаются")
            }
            if !seen.insert(card.id).inserted {
                throw AvedoDataError("tasks: повтор \(card.id)")
            }
            ranked.append((parsed.order, card))
        }
        return ranked.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.card.id < rhs.card.id
        }.map(\.card)
    }

    private func readDecisions() throws -> (decisions: [Decision], answers: [String: String], notes: [String: String]) {
        let files = try markdownFiles(in: decisionsURL, label: "decisions")
        var ranked: [(order: Int, decision: Decision, answer: String)] = []
        var notes: [String: String] = [:]
        var seen: Set<String> = []
        for url in files {
            let text = try readText(url)
            let parsed = try AvedoMarkdown.parse(text, file: url.lastPathComponent)
            let decision = try decision(from: parsed, file: url.lastPathComponent)
            let stem = url.deletingPathExtension().lastPathComponent
            if stem != decision.id {
                throw AvedoDataError("\(url.lastPathComponent): имя файла и id различаются")
            }
            if !seen.insert(decision.id).inserted {
                throw AvedoDataError("decisions: повтор \(decision.id)")
            }
            ranked.append((parsed.order, decision, parsed.answer))
            if parsed.note.contains(where: { !$0.isWhitespace }) {
                notes[decision.id] = parsed.note
            }
        }
        let ordered = ranked.sorted { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.decision.id < rhs.decision.id
        }
        var answers: [String: String] = [:]
        for item in ordered where !item.answer.isEmpty {
            answers[item.decision.id] = item.answer
        }
        return (ordered.map(\.decision), answers, notes)
    }

    private func card(from parsed: AvedoMarkdown.Document, file: String) throws -> WorkCard {
        try parsed.rejectUnknown(
            file: file,
            allowed: ["id", "order", "column", "quadrant", "parent", "needsTriage", "who", "comments", "commentEntries", "closed", "branches", "mail", "letters", "notes", "artifacts", "fieldDefinitions", "customFields"]
        )
        let id = try parsed.require("id", file: file)
        try validateID(id, file: file)
        guard let column = WorkColumn(rawValue: try parsed.require("column", file: file)) else {
            throw AvedoDataError("\(file): неизвестная колонка")
        }
        let quadrant = try parsed.integer("quadrant", file: file)
        guard (1 ... 4).contains(quadrant) else {
            throw AvedoDataError("\(file): квадрант вне 1...4")
        }
        var comments = 0
        if parsed.values["comments"] != nil {
            comments = try parsed.integer("comments", file: file)
            guard comments >= 0 else { throw AvedoDataError("\(file): comments меньше нуля") }
        }
        var parentID: String?
        if let rawParent = parsed.values["parent"] {
            let value = rawParent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                do {
                    try validateID(value, file: file)
                } catch {
                    throw AvedoDataError("\(file): parent не годится для идентификатора")
                }
                parentID = value
            }
        }
        var needsTriage = false
        if let rawTriage = parsed.values["needsTriage"] {
            switch rawTriage {
            case "true": needsTriage = true
            case "false": needsTriage = false
            default: throw AvedoDataError("\(file): needsTriage не true и не false")
            }
        }
        let who = parsed.values["who"].flatMap { $0.isEmpty ? nil : $0 }
        let closed = try parsed.values["closed"].map { try closedDay($0, file: file) }
        let branches = try branches(from: parsed, file: file)
        let mail = try mail(from: parsed, file: file)
        let letters = try letters(from: parsed, file: file)
        let notes = try notes(from: parsed, file: file)
        let artifacts = try artifacts(from: parsed, file: file)
        let customFields = try customFields(from: parsed, file: file)
        let commentEntries = try commentsList(from: parsed, file: file)
        let description = parsed.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return WorkCard(
            id: id,
            title: parsed.title,
            column: column,
            quadrant: quadrant,
            parentID: parentID,
            needsTriage: needsTriage,
            who: who,
            comments: max(comments, commentEntries.count),
            description: description,
            branches: branches,
            mail: mail,
            letters: letters,
            notes: notes,
            artifacts: artifacts,
            closed: closed,
            customFields: customFields,
            commentEntries: commentEntries
        )
    }

    private func commentsList(from parsed: AvedoMarkdown.Document, file: String) throws -> [TaskComment] {
        if parsed.lists["commentEntries"] != nil {
            throw AvedoDataError("\(file): commentEntries не список записей")
        }
        guard let raw = parsed.values["commentEntries"], !raw.isEmpty else { return [] }
        guard let data = raw.data(using: .utf8),
              let entries = try? JSONDecoder().decode([TaskComment].self, from: data) else {
            throw AvedoDataError("\(file): commentEntries не список записей")
        }
        return entries.filter { entry in
            let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return !entry.id.isEmpty && !text.isEmpty
        }
    }

    private func customFields(from parsed: AvedoMarkdown.Document, file: String) throws -> [String: String] {
        guard let raw = parsed.values["customFields"], !raw.isEmpty else { return [:] }
        guard let data = raw.data(using: .utf8),
              let values = try? JSONDecoder().decode([String: String].self, from: data) else {
            throw AvedoDataError("\(file): customFields не словарь значений")
        }
        return values
    }

    private func artifacts(from parsed: AvedoMarkdown.Document, file: String) throws -> [ArtifactLink] {
        if parsed.values["artifacts"] != nil {
            throw AvedoDataError("\(file): ссылки на артефакты должны быть списком")
        }
        guard let items = parsed.lists["artifacts"] else { return [] }
        var seen: Set<String> = []
        var links: [ArtifactLink] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let rawKey = String(parts[0])
            let title = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard let link = ArtifactLink(key: rawKey, title: title),
                  UUID(uuidString: link.id) != nil else { continue }
            guard seen.insert(link.id).inserted else { continue }
            links.append(link)
        }
        return links
    }

    private func notes(from parsed: AvedoMarkdown.Document, file: String) throws -> [TaskNoteLink] {
        if parsed.values["notes"] != nil {
            throw AvedoDataError("\(file): ссылки на заметки должны быть списком")
        }
        guard let items = parsed.lists["notes"] else { return [] }
        var seen: Set<String> = []
        var notes: [TaskNoteLink] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let rawKey = String(parts[0])
            guard let key = MailLinkKey.decode(rawKey),
                  !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            let title = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            guard seen.insert(key).inserted else { continue }
            notes.append(TaskNoteLink(noteID: key, title: title))
        }
        return notes
    }

    private func letters(from parsed: AvedoMarkdown.Document, file: String) throws -> [TaskLetterLink] {
        if parsed.values["letters"] != nil {
            throw AvedoDataError("\(file): ссылки на письма должны быть списком")
        }
        guard let items = parsed.lists["letters"] else { return [] }
        var seen: Set<String> = []
        var letters: [TaskLetterLink] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let rawKey = String(parts[0])
            guard let key = MailLinkKey.decode(rawKey), !key.isEmpty, MailLinkKey.parse(key) != nil else { continue }
            let subject = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let link = TaskLetterLink(key: key, subject: subject)
            guard seen.insert(link.linkKey).inserted else { continue }
            letters.append(link)
        }
        return letters
    }

    private func mail(from parsed: AvedoMarkdown.Document, file: String) throws -> [TaskMail] {
        if parsed.values["mail"] != nil {
            throw AvedoDataError("\(file): переписка должна быть списком")
        }
        guard let items = parsed.lists["mail"] else { return [] }
        var seen: Set<String> = []
        var mail: [TaskMail] = []
        for item in items {
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            let id = String(parts[0])
            guard !id.isEmpty, seen.insert(id).inserted else { continue }
            let title = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            mail.append(TaskMail(id: id, title: title))
        }
        return mail
    }

    private func branches(from parsed: AvedoMarkdown.Document, file: String) throws -> [TaskBranch] {
        if parsed.values["branches"] != nil {
            throw AvedoDataError("\(file): ветки должны быть списком")
        }
        guard let items = parsed.lists["branches"] else { return [] }
        var branches: [TaskBranch] = []
        for item in items {
            guard let colon = item.firstIndex(of: ":") else {
                throw AvedoDataError("\(file): неизвестная ветка")
            }
            let kindText = item[..<colon].trimmingCharacters(in: .whitespaces)
            guard let kind = TaskBranchKind(rawValue: kindText) else {
                throw AvedoDataError("\(file): неизвестная ветка")
            }
            let name = item[item.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            branches.append(TaskBranch(kind: kind, name: name))
        }
        return branches
    }

    private func decision(from parsed: AvedoMarkdown.Document, file: String) throws -> Decision {
        try parsed.rejectUnknown(
            file: file,
            allowed: ["id", "order", "group", "kind", "blocked", "options", "answer"]
        )
        let id = try parsed.require("id", file: file)
        try validateID(id, file: file)
        guard let group = DecisionGroup(rawValue: try parsed.require("group", file: file)) else {
            throw AvedoDataError("\(file): неизвестная группа")
        }
        let kind = try parsed.require("kind", file: file)
        guard !kind.isEmpty else { throw AvedoDataError("\(file): пустой kind") }
        guard let blockedText = parsed.values["blocked"] else {
            throw AvedoDataError("\(file): нет поля blocked")
        }
        let blocked: Bool
        switch blockedText {
        case "true": blocked = true
        case "false": blocked = false
        default: throw AvedoDataError("\(file): blocked не true и не false")
        }
        guard let options = parsed.lists["options"] else {
            throw AvedoDataError("\(file): нет списка options")
        }
        return Decision(id: id, group: group, kind: kind, title: parsed.title, options: options, blocked: blocked)
    }

    private func treeNode(_ node: TreeFileNode, file: String) throws -> TreeNode {
        try validateID(node.id, file: file)
        guard let kind = NodeKind(rawValue: node.kind) else {
            throw AvedoDataError("\(file): неизвестный вид узла \(node.id)")
        }
        let flag = try node.flag.map { raw -> NodeFlag in
            guard let flag = NodeFlag(rawValue: raw) else {
                throw AvedoDataError("\(file): неизвестный флаг \(node.id)")
            }
            return flag
        }
        let children = try (node.children ?? []).map { try treeNode($0, file: file) }
        return TreeNode(
            id: node.id,
            kind: kind,
            name: node.name,
            done: node.done,
            total: node.total,
            flag: flag,
            wait: node.wait,
            ago: node.ago,
            parent: node.parent,
            children: children
        )
    }

    private func markdownFiles(in folder: URL, label: String) throws -> [URL] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw AvedoDataError("нет папки \(label)")
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        return names.compactMap { name in
            guard name.hasSuffix(".md"), !name.hasPrefix(".") else { return nil }
            return folder.appendingPathComponent(name)
        }
    }

    private func removeStaleMarkdown(in folder: URL, keep: Set<String>) throws {
        let files = try markdownFiles(in: folder, label: folder.lastPathComponent)
        for file in files where !keep.contains(file.lastPathComponent) && isOwnedMarkdown(file) {
            do {
                try FileManager.default.removeItem(at: file)
            } catch {
                throw AvedoDataError("не удалён \(file.lastPathComponent)")
            }
            writtenBytes[file.path] = nil
        }
    }

    private func isOwnedMarkdown(_ file: URL) -> Bool {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        let stem = file.deletingPathExtension().lastPathComponent
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "---" else { return false }
        for line in lines.dropFirst() {
            if line == "---" { break }
            guard line.hasPrefix("id:") else { continue }
            let value = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\"")).isEmpty == false
                && value.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == stem
        }
        return false
    }

    private func readText(_ url: URL) throws -> String {
        let data = try readData(url, failure: "не прочитан \(url.lastPathComponent)")
        writtenBytes[url.path] = data
        guard let text = String(data: data, encoding: .utf8) else {
            throw AvedoDataError("не прочитан \(url.lastPathComponent)")
        }
        return text
    }

    private func readData(_ url: URL, failure: String) throws -> Data {
        fileReads += 1
        do {
            return try Data(contentsOf: url)
        } catch {
            throw AvedoDataError(failure)
        }
    }

    private func readJSON<T: Decodable>(_ name: String) throws -> T {
        let url = directory.appendingPathComponent(name)
        let data = try readData(url, failure: "нет файла \(name)")
        writtenBytes[url.path] = data
        do {
            return try jsonDecoder.decode(T.self, from: data)
        } catch {
            throw AvedoDataError("\(name): поля не сходятся")
        }
    }

    private func write(_ data: Data, to url: URL) throws {
        let key = url.path
        if writtenBytes[key] == data, FileManager.default.fileExists(atPath: key) {
            return
        }
        do {
            try JSONFile.writeAtomically(data, to: url)
            writtenBytes[key] = data
        } catch {
            throw AvedoDataError("не записан \(url.lastPathComponent)")
        }
    }

    private func fileName(_ id: String) throws -> String {
        try validateID(id, file: id)
        return "\(id).md"
    }

    private func closedDay(_ raw: String, file: String) throws -> String {
        let parts = raw.split(separator: "-")
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            throw AvedoDataError("\(file): дата закрытия не день")
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else {
            throw AvedoDataError("\(file): дата закрытия не день")
        }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else {
            throw AvedoDataError("\(file): дата закрытия не день")
        }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private func validateID(_ id: String, file: String) throws {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.")
        guard let first = id.unicodeScalars.first, CharacterSet.letters.contains(first), first.isASCII else {
            throw AvedoDataError("\(file): id не годится для имени файла")
        }
        guard id.count <= 80, id.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw AvedoDataError("\(file): id не годится для имени файла")
        }
    }

    private func taskMarkdown(_ card: WorkCard, order: Int) -> String {
        var lines = [
            "---",
            "id: \(AvedoMarkdown.scalar(card.id))",
            "order: \(order)",
            "column: \(card.column.rawValue)",
            "quadrant: \(card.quadrant)",
        ]
        if let parentID = card.parentID {
            lines.append("parent: \(AvedoMarkdown.scalar(parentID))")
        }
        if card.needsTriage {
            lines.append("needsTriage: true")
        }
        if let who = card.who {
            lines.append("who: \(AvedoMarkdown.scalar(who))")
        }
        if card.comments > 0 {
            lines.append("comments: \(card.comments)")
        }
        if let closed = card.closed {
            lines.append("closed: \(AvedoMarkdown.scalar(closed))")
        }
        if !card.branches.isEmpty {
            lines.append("branches:")
            for branch in card.branches {
                let item = "\(branch.kind.rawValue): \(branch.name)"
                lines.append("  - \(AvedoMarkdown.scalar(item))")
            }
        }
        if !card.mail.isEmpty {
            lines.append("mail:")
            for item in card.mail {
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let line = title.isEmpty ? item.id : "\(item.id) \(title)"
                lines.append("  - \(AvedoMarkdown.scalar(line))")
            }
        }
        if !card.letters.isEmpty {
            lines.append("letters:")
            for item in card.letters {
                let key = MailLinkKey.encode(item.linkKey)
                let subject = item.subject.trimmingCharacters(in: .whitespacesAndNewlines)
                let line = subject.isEmpty ? key : "\(key) \(subject)"
                lines.append("  - \(AvedoMarkdown.scalar(line))")
            }
        }
        if !card.notes.isEmpty {
            lines.append("notes:")
            for item in card.notes {
                let key = MailLinkKey.encode(item.noteID)
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let line = title.isEmpty ? key : "\(key) \(title)"
                lines.append("  - \(AvedoMarkdown.scalar(line))")
            }
        }
        if !card.artifacts.isEmpty {
            lines.append("artifacts:")
            for item in card.artifacts {
                let key = item.key
                let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let line = title.isEmpty ? key : "\(key) \(title)"
                lines.append("  - \(AvedoMarkdown.scalar(line))")
            }
        }
        if !card.customFields.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let data = try? encoder.encode(card.customFields),
               let json = String(data: data, encoding: .utf8) {
                lines.append("customFields: \(AvedoMarkdown.scalar(json))")
            }
        }
        if !card.commentEntries.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let data = try? encoder.encode(card.commentEntries),
               let json = String(data: data, encoding: .utf8) {
                lines.append("commentEntries: \(AvedoMarkdown.scalar(json))")
            }
        }
        lines.append("---")
        lines.append("")
        lines.append(card.title)
        return AvedoMarkdown.finish(lines, note: card.description)
    }

    private func decisionMarkdown(_ decision: Decision, order: Int, answer: String, note: String?) -> String {
        var lines = [
            "---",
            "id: \(AvedoMarkdown.scalar(decision.id))",
            "order: \(order)",
            "group: \(decision.group.rawValue)",
            "kind: \(AvedoMarkdown.scalar(decision.kind))",
            "blocked: \(decision.blocked ? "true" : "false")",
            "options:",
        ]
        for option in decision.options {
            lines.append("  - \(AvedoMarkdown.scalar(option))")
        }
        lines.append("answer: \(AvedoMarkdown.scalar(answer))")
        lines.append("---")
        lines.append("")
        lines.append(decision.title)
        return AvedoMarkdown.finish(lines, note: note)
    }

    private func settingsFile(_ settings: AvedoSettings) -> SettingsFile {
        let choice = settings.embedding
        let storesEmbedding = !choice.isDefault
        return SettingsFile(
            cardID: settings.place.cardID,
            commands: settings.commands.map { command in
                CommandFile(
                    arguments: command.arguments,
                    executable: command.executable,
                    id: command.id,
                    oneShotFlags: command.oneShotFlags.isEmpty ? nil : command.oneShotFlags,
                    title: command.title
                )
            },
            embeddingModel: storesEmbedding ? choice.name : nil,
            embeddingProvider: storesEmbedding ? choice.provider.rawValue : nil,
            embeddingBaseURL: choice.baseURL.isEmpty ? nil : choice.baseURL,
            expanded: settings.expanded.sorted(),
            section: settings.place.section.rawValue,
            showClosed: settings.showClosed,
            showManage: settings.showManage,
            showProject: settings.showProject,
            taskLayout: settings.place.taskLayout.rawValue,
            hiddenSections: settings.hiddenSections.isEmpty ? nil : settings.hiddenSections.map(\.rawValue).sorted(),
            taskFields: settings.taskFields.isEmpty ? nil : settings.taskFields,
            mailAccountOrder: settings.mailAccountOrder.isEmpty ? nil : settings.mailAccountOrder,
            mailMailboxOrder: settings.mailMailboxOrder.isEmpty ? nil : settings.mailMailboxOrder,
            mailCollapsedAccounts: settings.mailCollapsedAccounts.isEmpty ? nil : settings.mailCollapsedAccounts,
            mailFavoriteMailboxes: settings.mailFavoriteMailboxes.isEmpty ? nil : settings.mailFavoriteMailboxes,
            mailBlockedSenders: settings.mailBlockedSenders.isEmpty ? nil : settings.mailBlockedSenders,
            legacyTreeMigrated: settings.legacyTreeMigrated ? true : nil,
            spotlightEnabled: settings.spotlightEnabled ? true : nil,
            mcpEnabled: settings.mcpEnabled ? true : nil,
            mcpAllowTaskWrites: settings.mcpAllowTaskWrites ? true : nil
        )
    }

    private func treeFile(_ node: TreeNode) -> TreeFileNode {
        TreeFileNode(
            ago: node.ago,
            children: node.children.map(treeFile),
            done: node.done,
            flag: node.flag?.rawValue,
            id: node.id,
            kind: node.kind.rawValue,
            name: node.name,
            parent: node.parent,
            total: node.total,
            wait: node.wait
        )
    }

    private let jsonDecoder = JSONDecoder()
}

/// Типизированное дерево JSON для проверки формы полей до `Codable`-декодирования.
private enum JSONValue: Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    var isArray: Bool {
        if case .array = self { return true }
        return false
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "unsupported JSON value"
            )
        }
    }
}

private struct CommandFile: Codable {
    var arguments: [String]
    var executable: String
    var id: String
    var oneShotFlags: [String]?
    var title: String
}

// Старый ключ selectedCommand в settings.json намеренно не объявлен:
// JSONDecoder его игнорирует, а новое сохранение его не пишет.
private struct SettingsFile: Codable {
    var cardID: String?
    var commands: [CommandFile]?
    var embeddingModel: String?
    var embeddingProvider: String?
    var embeddingBaseURL: String?
    var expanded: [String]
    var section: String
    var showClosed: Bool
    var showManage: Bool
    var showProject: Bool
    var taskLayout: String
    var hiddenSections: [String]?
    var taskFields: [TaskFieldDefinition]?
    var mailAccountOrder: [String]?
    var mailMailboxOrder: [String]?
    var mailCollapsedAccounts: [String]?
    var mailFavoriteMailboxes: [String]?
    var mailBlockedSenders: [String]?
    var legacyTreeMigrated: Bool?
    var spotlightEnabled: Bool?
    var mcpEnabled: Bool?
    var mcpAllowTaskWrites: Bool?
}

private struct TreeFile: Codable {
    var nodes: [TreeFileNode]
}

private struct TreeFileNode: Codable {
    var ago: String?
    var children: [TreeFileNode]?
    var done: Int
    var flag: String?
    var id: String
    var kind: String
    var name: String
    var parent: String?
    var total: Int
    var wait: String?
}

enum AvedoMarkdown {
    struct Document {
        var values: [String: String]
        var lists: [String: [String]]
        var order: Int
        var title: String
        var answer: String
        var note: String

        func require(_ key: String, file: String) throws -> String {
            guard let value = values[key] else {
                throw AvedoDataError("\(file): нет поля \(key)")
            }
            return value
        }

        func integer(_ key: String, file: String) throws -> Int {
            let raw = try require(key, file: file)
            guard let number = Int(raw), String(number) == raw else {
                throw AvedoDataError("\(file): поле \(key) не целое число")
            }
            return number
        }

        func rejectUnknown(file: String, allowed: Set<String>) throws {
            let keys = Set(values.keys).union(lists.keys)
            if let extra = keys.subtracting(allowed).sorted().first {
                throw AvedoDataError("\(file): неизвестное поле \(extra)")
            }
        }
    }

    static func scalar(_ value: String) -> String {
        let plain = value.unicodeScalars.allSatisfy { scalar in
            (scalar >= "a" && scalar <= "z")
                || (scalar >= "A" && scalar <= "Z")
                || (scalar >= "0" && scalar <= "9")
                || scalar == "-" || scalar == "_" || scalar == "."
        }
        if !value.isEmpty && plain { return value }
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func parse(_ text: String, file: String) throws -> Document {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.hasPrefix("---\n") else {
            throw AvedoDataError("\(file): нет шапки")
        }
        let rest = normalized.dropFirst(4)
        guard let end = rest.range(of: "\n---\n") else {
            throw AvedoDataError("\(file): шапка не закрыта")
        }
        let header = String(rest[..<end.lowerBound])
        let body = String(rest[end.upperBound...])
        let bodyLines = body.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let titleIndex = bodyLines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
            throw AvedoDataError("\(file): нет заголовка")
        }
        let title = bodyLines[titleIndex].trimmingCharacters(in: .whitespaces)
        let note = bodyLines.dropFirst(titleIndex + 1).joined(separator: "\n")
        var values: [String: String] = [:]
        var lists: [String: [String]] = [:]
        var listKey: String?
        for rawLine in header.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine)
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            if line.hasPrefix("  - ") {
                guard let listKey else { throw AvedoDataError("\(file): список без поля") }
                lists[listKey, default: []].append(unquote(String(line.dropFirst(4))))
                continue
            }
            listKey = nil
            guard let colon = line.firstIndex(of: ":") else {
                throw AvedoDataError("\(file): строка без поля")
            }
            let key = String(line[..<colon])
            if values[key] != nil || lists[key] != nil {
                throw AvedoDataError("\(file): повтор поля \(key)")
            }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if value.isEmpty {
                listKey = key
                lists[key] = []
            } else {
                values[key] = unquote(value)
            }
        }
        guard let orderText = values["order"], let order = Int(orderText), String(order) == orderText else {
            throw AvedoDataError("\(file): нет целого order")
        }
        return Document(
            values: values,
            lists: lists,
            order: order,
            title: title,
            answer: values["answer"] ?? "",
            note: note
        )
    }

    static func finish(_ lines: [String], note: String?) -> String {
        var text = lines.joined(separator: "\n") + "\n"
        if let note, note.contains(where: { !$0.isWhitespace }) {
            if !note.hasPrefix("\n") { text += "\n" }
            text += note
            if !text.hasSuffix("\n") { text += "\n" }
        }
        return text
    }

    private static func unquote(_ raw: String) -> String {
        guard raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") else { return raw }
        var result = ""
        var escaping = false
        for character in raw.dropFirst().dropLast() {
            if escaping {
                result.append(character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }
}
