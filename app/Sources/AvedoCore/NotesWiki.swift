import Foundation

/// Виды сущностей, к которым привязываются папки заметок (ключ маппинга: "entityKind:entityID").
public enum NotesWikiEntityKind {
    public static let company = "company"
    public static let contract = "contract"
    public static let contractNode = "contractNode"
    public static let treeNode = "treeNode"
}

/// Корневая папка вики в Apple Notes («Avedo»).
public struct NotesFolderRoot: Codable, Equatable, Sendable {
    public var account: String
    public var folderID: String
    public var name: String

    public init(account: String, folderID: String, name: String) {
        self.account = account
        self.folderID = folderID
        self.name = name
    }
}

/// Запись маппинга сущности Avedo на папку Notes.
public struct NotesFolderEntry: Codable, Equatable, Sendable {
    public var entityKind: String
    public var entityID: String
    public var folderID: String
    public var name: String
    public var account: String
    public var parentEntityKey: String?
    public var parentID: String?

    public init(
        entityKind: String,
        entityID: String,
        folderID: String,
        name: String,
        account: String,
        parentEntityKey: String? = nil,
        parentID: String? = nil
    ) {
        self.entityKind = entityKind
        self.entityID = entityID
        self.folderID = folderID
        self.name = name
        self.account = account
        self.parentEntityKey = parentEntityKey
        self.parentID = parentID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entityKind = try container.decodeIfPresent(String.self, forKey: .entityKind) ?? ""
        entityID = try container.decodeIfPresent(String.self, forKey: .entityID) ?? ""
        folderID = try container.decodeIfPresent(String.self, forKey: .folderID) ?? ""
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        account = try container.decodeIfPresent(String.self, forKey: .account) ?? ""
        parentEntityKey = try container.decodeIfPresent(String.self, forKey: .parentEntityKey)
        parentID = try container.decodeIfPresent(String.self, forKey: .parentID)
    }

    public var entityKey: String {
        NotesFolderMap.entityKey(entityKind: entityKind, entityID: entityID)
    }
}

/// Локальный маппинг сущностей Avedo на папки Apple Notes
/// (Application Support/Avedo/notes-folders.json).
public struct NotesFolderMap: Codable, Equatable, Sendable {
    public var root: NotesFolderRoot?
    public var entries: [String: NotesFolderEntry]

    public init(root: NotesFolderRoot? = nil, entries: [String: NotesFolderEntry] = [:]) {
        self.root = root
        self.entries = entries
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        root = try container.decodeIfPresent(NotesFolderRoot.self, forKey: .root)
        entries = try container.decodeIfPresent([String: NotesFolderEntry].self, forKey: .entries) ?? [:]
    }

    public static func entityKey(entityKind: String, entityID: String) -> String {
        "\(entityKind):\(entityID)"
    }

    public var isEmpty: Bool {
        root == nil && entries.isEmpty
    }

    public var folderIDs: Set<String> {
        Set(entries.values.map(\.folderID).filter { !$0.isEmpty })
    }

    public func entry(forKey key: String) -> NotesFolderEntry? {
        entries[key]
    }

    public func entry(entityKind: String, entityID: String) -> NotesFolderEntry? {
        entries[Self.entityKey(entityKind: entityKind, entityID: entityID)]
    }

    public func entry(forFolderID folderID: String) -> NotesFolderEntry? {
        guard !folderID.isEmpty else { return nil }
        return entries.values.first { $0.folderID == folderID }
    }

    public mutating func upsert(_ entry: NotesFolderEntry) {
        entries[entry.entityKey] = entry
    }

    public mutating func remove(entityKind: String, entityID: String) {
        entries.removeValue(forKey: Self.entityKey(entityKind: entityKind, entityID: entityID))
    }

    public func normalized() -> NotesFolderMap {
        var result = NotesFolderMap()
        if let root, !root.folderID.isEmpty {
            result.root = root
        }
        for entry in entries.values
        where !entry.folderID.isEmpty && !entry.entityKind.isEmpty && !entry.entityID.isEmpty {
            result.entries[entry.entityKey] = entry
        }
        return result
    }

    /// Загрузка маппинга. Отсутствующий/битый JSON — пустой маппинг.
    public static func load(from url: URL?) -> NotesFolderMap {
        guard let url,
              let data = try? Data(contentsOf: url),
              !data.isEmpty,
              let decoded = try? JSONDecoder().decode(NotesFolderMap.self, from: data) else {
            return NotesFolderMap()
        }
        return decoded.normalized()
    }

    /// Атомарная запись маппинга. Без URL файл не трогается.
    public func save(to url: URL?) {
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(self)
            try data.write(to: url, options: .atomic)
        } catch {
            // Маппинг — вспомогательный файл: ошибка записи не должна ронять приложение.
        }
    }
}

public enum NotesWikiNodeKind: Equatable, Hashable, Sendable {
    case all
    case unlinked
    case otherFolders
    case otherFolder
    case companiesGroup
    case company
    case contractsGroup
    case orphanContractsGroup
    case contract
    case childGroup(ContractNodeKind)
    case contractChild
    case projectsGroup
    case project
    case treeNode(NodeKind)

    /// Узел — сущность Avedo (имеет entityKind/entityID и свою папку в маппинге).
    public var isEntity: Bool {
        switch self {
        case .company, .contract, .contractChild, .project, .treeNode:
            return true
        default:
            return false
        }
    }

    /// Узел соответствует реальной папке Notes в цепочке (сущность или группа-раздел).
    public var isFolderSegment: Bool {
        switch self {
        case .companiesGroup, .contractsGroup, .orphanContractsGroup, .childGroup,
             .projectsGroup, .company, .contract, .contractChild, .project, .treeNode:
            return true
        default:
            return false
        }
    }
}

public struct NotesWikiNode: Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: NotesWikiNodeKind
    public var title: String
    public var parentID: String?
    public var entityKind: String?
    public var entityID: String?
    public var folderID: String?
    /// Свои заметки: непосредственно в папке этой сущности.
    public var noteCount: Int
    /// Рекурсивно: свои заметки плюс заметки дочерних узлов и вложенных папок.
    public var totalCount: Int
    public var children: [NotesWikiNode]

    public init(
        id: String,
        kind: NotesWikiNodeKind,
        title: String,
        parentID: String? = nil,
        entityKind: String? = nil,
        entityID: String? = nil,
        folderID: String? = nil,
        noteCount: Int = 0,
        totalCount: Int = 0,
        children: [NotesWikiNode] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.parentID = parentID
        self.entityKind = entityKind
        self.entityID = entityID
        self.folderID = folderID
        self.noteCount = noteCount
        self.totalCount = totalCount
        self.children = children
    }

    public var entityKey: String? {
        guard let entityKind, let entityID else { return nil }
        return NotesFolderMap.entityKey(entityKind: entityKind, entityID: entityID)
    }
}

/// Один сегмент физической цепочки папок Notes от корня к сущности.
/// Сегменты-группы («Заказчики и контрагенты», «Договоры», «Приложения»…) не
/// хранятся в маппинге и находятся/создаются по имени под родителем.
public struct NotesWikiFolderStep: Equatable, Sendable {
    public var name: String
    public var entityKind: String?
    public var entityID: String?
    public var parentEntityKey: String?

    public init(
        name: String,
        entityKind: String? = nil,
        entityID: String? = nil,
        parentEntityKey: String? = nil
    ) {
        self.name = name
        self.entityKind = entityKind
        self.entityID = entityID
        self.parentEntityKey = parentEntityKey
    }
}

/// Построенное дерево вики заметок вместе с индексом узлов.
public struct NotesWikiSnapshot: Equatable, Sendable {
    public var roots: [NotesWikiNode]
    public var nodes: [String: NotesWikiNode]
    public var unlinkedNoteIDs: [String]
    public var otherFolderSubtreeIDs: Set<String>

    public init(
        roots: [NotesWikiNode],
        nodes: [String: NotesWikiNode],
        unlinkedNoteIDs: [String],
        otherFolderSubtreeIDs: Set<String>
    ) {
        self.roots = roots
        self.nodes = nodes
        self.unlinkedNoteIDs = unlinkedNoteIDs
        self.otherFolderSubtreeIDs = otherFolderSubtreeIDs
    }

    public static let empty = NotesWikiSnapshot(
        roots: [],
        nodes: [:],
        unlinkedNoteIDs: [],
        otherFolderSubtreeIDs: []
    )

    public func node(_ id: String) -> NotesWikiNode? {
        nodes[id]
    }

    /// Цепочка папок Notes от группы верхнего уровня до узла включительно.
    /// Для системных узлов (всё/без привязки/другие папки) — nil.
    public func folderPath(for nodeID: String) -> [NotesWikiFolderStep]? {
        guard let node = nodes[nodeID] else { return nil }
        return folderPath(for: node)
    }

    public func folderPath(for node: NotesWikiNode) -> [NotesWikiFolderStep]? {
        var chain: [NotesWikiNode] = []
        var seen = Set<String>()
        var current: NotesWikiNode? = nodes[node.id] ?? node
        while let item = current {
            guard seen.insert(item.id).inserted else { break }
            chain.append(item)
            if let parentID = item.parentID, let parent = nodes[parentID] {
                current = parent
            } else {
                current = nil
            }
        }
        chain.reverse()
        var steps: [NotesWikiFolderStep] = []
        var lastEntityKey: String?
        for item in chain {
            guard item.kind.isFolderSegment else { return nil }
            if item.kind.isEntity,
               let entityKind = item.entityKind, !entityKind.isEmpty,
               let entityID = item.entityID, !entityID.isEmpty {
                let name = NotesWiki.folderName(item.title, fallback: entityID)
                steps.append(NotesWikiFolderStep(
                    name: name,
                    entityKind: entityKind,
                    entityID: entityID,
                    parentEntityKey: lastEntityKey
                ))
                lastEntityKey = NotesFolderMap.entityKey(entityKind: entityKind, entityID: entityID)
            } else {
                steps.append(NotesWikiFolderStep(
                    name: NotesWiki.folderName(item.title, fallback: item.id)
                ))
            }
        }
        return steps.isEmpty ? nil : steps
    }
}

struct NotesWikiCacheKey: Equatable {
    let treeVersion: Int
    let companiesVersion: Int
    let contractsVersion: Int
    let notesLink: NotesLink
    let folderMap: NotesFolderMap
}

struct NotesWikiCacheEntry {
    let key: NotesWikiCacheKey
    let snapshot: NotesWikiSnapshot
}

/// Построение дерева сущностей и санитизация имён папок.
public enum NotesWiki {
    public static let rootFolderName = "Avedo"
    public static let allTitle = deskLocalized("Все заметки")
    public static let unlinkedTitle = deskLocalized("Без привязки")
    public static let otherFoldersTitle = deskLocalized("Другие папки Notes")
    public static let companiesGroupTitle = deskLocalized("Заказчики и контрагенты")
    public static let contractsGroupTitle = deskLocalized("Договоры")
    public static let orphanContractsTitle = deskLocalized("Договоры без заказчика")
    public static let projectsGroupTitle = deskLocalized("Проекты")
    public static let fallbackFolderTitle = "Без названия"

    static let childKindOrder: [ContractNodeKind] = [.amendment, .appendix, .epic, .work]

    /// Имя папки Notes: без `/`, без лишних пробелов, пустое → fallback/id.
    public static func folderName(_ raw: String, fallback: String = "") -> String {
        let cleaned = collapse(raw, replacingSlashWith: "-")
        if !cleaned.isEmpty { return cleaned }
        let cleanedFallback = collapse(fallback, replacingSlashWith: "-")
        return cleanedFallback.isEmpty ? fallbackFolderTitle : cleanedFallback
    }

    public static func displayTitle(_ raw: String, fallback: String = "") -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let trimmedFallback = fallback.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedFallback.isEmpty ? fallbackFolderTitle : trimmedFallback
    }

    public static func childGroupTitle(_ kind: ContractNodeKind) -> String {
        switch kind {
        case .amendment: return "Доп. соглашения"
        case .appendix: return deskLocalized("Приложения")
        case .epic: return deskLocalized("Эпики")
        case .work: return deskLocalized("Работы")
        case .contract: return deskLocalized("Договоры")
        }
    }

    private static func collapse(_ raw: String, replacingSlashWith replacement: String) -> String {
        let noSlash = raw.replacingOccurrences(of: "/", with: replacement)
        return noSlash
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// Подмножество id папок: сама папка и все вложенные в неё (по picture.folders).
    public static func folderSubtreeIDs(_ folderID: String, folders: [AvedoNoteFolder]) -> Set<String> {
        guard !folderID.isEmpty else { return [] }
        let index = NotesFolderIndex(folders)
        if index.byID[folderID] == nil { return [folderID] }
        return index.subtreeIDs(of: folderID)
    }

    static func uniqueNotes(_ notes: [AvedoNoteSummary]) -> [AvedoNoteSummary] {
        var seen = Set<String>()
        var result: [AvedoNoteSummary] = []
        result.reserveCapacity(notes.count)
        for note in notes where seen.insert(note.id).inserted {
            result.append(note)
        }
        return result
    }

    public static func buildSnapshot(
        companies: [Company],
        contracts: [ContractNode],
        tree: [TreeNode],
        picture: NotesPicture?,
        map: NotesFolderMap
    ) -> NotesWikiSnapshot {
        let folders = picture?.folders ?? []
        let index = NotesFolderIndex(folders)
        let notes = uniqueNotes(picture?.notes ?? [])
        var direct: [String: Int] = [:]
        for note in notes {
            direct[note.folderID, default: 0] += 1
        }

        let rootID = map.root?.folderID
        let rootSubtree: Set<String> = {
            guard let rootID, !rootID.isEmpty, index.byID[rootID] != nil else { return [] }
            return index.subtreeIDs(of: rootID)
        }()

        func folderOwn(_ folderID: String?) -> Int {
            guard let folderID, !folderID.isEmpty else { return 0 }
            return direct[folderID] ?? 0
        }

        func folderSubtreeNoteCount(_ folderID: String?) -> Int {
            guard let folderID, !folderID.isEmpty else { return 0 }
            let subtree: Set<String>
            if index.byID[folderID] != nil {
                subtree = index.subtreeIDs(of: folderID)
            } else {
                subtree = [folderID]
            }
            return subtree.reduce(0) { $0 + (direct[$1] ?? 0) }
        }

        func entityTotal(folderID: String?, own: Int, children: [NotesWikiNode]) -> Int {
            let treeTotal = folderSubtreeNoteCount(folderID)
            let byChildren = own + children.reduce(0) { $0 + $1.totalCount }
            return max(treeTotal, byChildren)
        }

        // MARK: Договоры

        func buildChildGroups(of children: [ContractNode], parentID: String, parentEntityKey: String) -> [NotesWikiNode] {
            var groups: [NotesWikiNode] = []
            for kind in childKindOrder {
                let items = children.filter { $0.kind == kind }
                guard !items.isEmpty else { continue }
                let groupID = "\(parentID):group:\(kind.rawValue)"
                let childNodes = items.map { buildContractChild($0, parentID: groupID, parentEntityKey: parentEntityKey) }
                groups.append(NotesWikiNode(
                    id: groupID,
                    kind: .childGroup(kind),
                    title: childGroupTitle(kind),
                    parentID: parentID,
                    noteCount: 0,
                    totalCount: childNodes.reduce(0) { $0 + $1.totalCount },
                    children: childNodes
                ))
            }
            return groups
        }

        func buildContractChild(_ node: ContractNode, parentID: String, parentEntityKey: String) -> NotesWikiNode {
            let id = "contractChild:\(node.id)"
            let kind = NotesWikiEntityKind.contractNode
            let folderID = map.entry(entityKind: kind, entityID: node.id)?.folderID
            let children = buildChildGroups(
                of: node.children,
                parentID: id,
                parentEntityKey: NotesFolderMap.entityKey(entityKind: kind, entityID: node.id)
            )
            let own = folderOwn(folderID)
            let total = entityTotal(folderID: folderID, own: own, children: children)
            return NotesWikiNode(
                id: id,
                kind: .contractChild,
                title: displayTitle(node.title, fallback: node.id),
                parentID: parentID,
                entityKind: kind,
                entityID: node.id,
                folderID: folderID,
                noteCount: own,
                totalCount: total,
                children: children
            )
        }

        func buildContract(_ node: ContractNode, parentID: String) -> NotesWikiNode {
            let id = "contract:\(node.id)"
            let kind = NotesWikiEntityKind.contract
            let folderID = map.entry(entityKind: kind, entityID: node.id)?.folderID
            let children = buildChildGroups(
                of: node.children,
                parentID: id,
                parentEntityKey: NotesFolderMap.entityKey(entityKind: kind, entityID: node.id)
            )
            let own = folderOwn(folderID)
            let total = entityTotal(folderID: folderID, own: own, children: children)
            return NotesWikiNode(
                id: id,
                kind: .contract,
                title: displayTitle(node.title, fallback: node.id),
                parentID: parentID,
                entityKind: kind,
                entityID: node.id,
                folderID: folderID,
                noteCount: own,
                totalCount: total,
                children: children
            )
        }

        let contractRoots = contracts.filter { $0.kind == .contract }
        let companyIDs = Set(companies.map(\.id))

        func buildCompany(_ company: Company) -> NotesWikiNode {
            let id = "company:\(company.id)"
            let kind = NotesWikiEntityKind.company
            let folderID = map.entry(entityKind: kind, entityID: company.id)?.folderID
            let ownContracts = contractRoots.filter { $0.companyID == company.id }
            let groupID = "\(id):contracts"
            let contractNodes = ownContracts.map { buildContract($0, parentID: groupID) }
            let contractsGroup = NotesWikiNode(
                id: groupID,
                kind: .contractsGroup,
                title: contractsGroupTitle,
                parentID: id,
                noteCount: 0,
                totalCount: contractNodes.reduce(0) { $0 + $1.totalCount },
                children: contractNodes
            )
            let own = folderOwn(folderID)
            let children = [contractsGroup]
            let total = entityTotal(folderID: folderID, own: own, children: children)
            return NotesWikiNode(
                id: id,
                kind: .company,
                title: displayTitle(company.name, fallback: company.id),
                parentID: "companiesGroup",
                entityKind: kind,
                entityID: company.id,
                folderID: folderID,
                noteCount: own,
                totalCount: total,
                children: children
            )
        }

        var companyNodes = companies.map(buildCompany)
        let orphanContracts = contractRoots.filter { node in
            guard let companyID = node.companyID, !companyID.isEmpty else { return true }
            return !companyIDs.contains(companyID)
        }
        if !orphanContracts.isEmpty {
            let groupID = "contractsWithoutCompany"
            let nodes = orphanContracts.map { buildContract($0, parentID: groupID) }
            companyNodes.append(NotesWikiNode(
                id: groupID,
                kind: .orphanContractsGroup,
                title: orphanContractsTitle,
                parentID: "companiesGroup",
                noteCount: 0,
                totalCount: nodes.reduce(0) { $0 + $1.totalCount },
                children: nodes
            ))
        }
        let companiesGroup = NotesWikiNode(
            id: "companiesGroup",
            kind: .companiesGroup,
            title: companiesGroupTitle,
            noteCount: 0,
            totalCount: companyNodes.reduce(0) { $0 + $1.totalCount },
            children: companyNodes
        )

        // MARK: Проекты (только project и вложенные epic)

        func buildTreeNode(_ node: TreeNode, parentID: String) -> NotesWikiNode {
            let id = "tree:\(node.id)"
            let kind = NotesWikiEntityKind.treeNode
            let folderID = map.entry(entityKind: kind, entityID: node.id)?.folderID
            let nodeKind: NotesWikiNodeKind = node.kind == .project ? .project : .treeNode(node.kind)
            let epicChildren = node.children
                .filter { $0.kind == .epic }
                .map { buildTreeNode($0, parentID: id) }
            let own = folderOwn(folderID)
            let total = entityTotal(folderID: folderID, own: own, children: epicChildren)
            return NotesWikiNode(
                id: id,
                kind: nodeKind,
                title: displayTitle(node.name, fallback: node.id),
                parentID: parentID,
                entityKind: kind,
                entityID: node.id,
                folderID: folderID,
                noteCount: own,
                totalCount: total,
                children: epicChildren
            )
        }

        let projectNodes = tree
            .filter { $0.kind == .project }
            .map { buildTreeNode($0, parentID: "projectsGroup") }
        let projectsGroup = NotesWikiNode(
            id: "projectsGroup",
            kind: .projectsGroup,
            title: projectsGroupTitle,
            noteCount: 0,
            totalCount: projectNodes.reduce(0) { $0 + $1.totalCount },
            children: projectNodes
        )

        // MARK: Активные сущности и «привязанные» папки

        var activeKeys = Set<String>()
        func collectKeys(_ nodes: [NotesWikiNode]) {
            for node in nodes {
                if let key = node.entityKey { activeKeys.insert(key) }
                collectKeys(node.children)
            }
        }
        collectKeys(companyNodes)
        collectKeys(projectNodes)

        var attachedFolderIDs = Set<String>()
        for (key, entry) in map.entries where activeKeys.contains(key) && !entry.folderID.isEmpty {
            if index.byID[entry.folderID] != nil {
                attachedFolderIDs.formUnion(index.subtreeIDs(of: entry.folderID))
            } else {
                attachedFolderIDs.insert(entry.folderID)
            }
        }

        // MARK: Другие папки Notes вне корня «Avedo»

        var otherTopIDs: [String] = []
        for top in index.topIDs {
            if rootSubtree.contains(top) { continue }
            let subtree = index.subtreeIDs(of: top)
            if !attachedFolderIDs.isDisjoint(with: subtree) { continue }
            otherTopIDs.append(top)
        }
        var otherSubtreeIDs = Set<String>()
        var otherNodes: [NotesWikiNode] = []
        for top in otherTopIDs {
            let subtree = index.subtreeIDs(of: top)
            otherSubtreeIDs.formUnion(subtree)
            let folder = index.byID[top]
            let title = folder.map { displayTitle($0.name, fallback: $0.id) } ?? top
            let own = direct[top] ?? 0
            let total = subtree.reduce(0) { $0 + (direct[$1] ?? 0) }
            otherNodes.append(NotesWikiNode(
                id: "otherFolder:\(top)",
                kind: .otherFolder,
                title: title,
                parentID: "otherFolders",
                folderID: top,
                noteCount: own,
                totalCount: total,
                children: []
            ))
        }
        otherNodes.sort { lhs, rhs in
            let order = lhs.title.localizedCaseInsensitiveCompare(rhs.title)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }
        let otherFoldersGroup = NotesWikiNode(
            id: "otherFolders",
            kind: .otherFolders,
            title: otherFoldersTitle,
            noteCount: 0,
            totalCount: otherNodes.reduce(0) { $0 + $1.totalCount },
            children: otherNodes
        )

        // MARK: Без привязки и все заметки

        var unlinkedIDs: [String] = []
        for note in notes {
            if attachedFolderIDs.contains(note.folderID) { continue }
            if otherSubtreeIDs.contains(note.folderID) { continue }
            unlinkedIDs.append(note.id)
        }
        let allNode = NotesWikiNode(
            id: "all",
            kind: .all,
            title: allTitle,
            noteCount: notes.count,
            totalCount: notes.count,
            children: []
        )
        let unlinkedNode = NotesWikiNode(
            id: "unlinked",
            kind: .unlinked,
            title: unlinkedTitle,
            noteCount: unlinkedIDs.count,
            totalCount: unlinkedIDs.count,
            children: []
        )

        let roots: [NotesWikiNode] = [
            allNode,
            unlinkedNode,
            otherFoldersGroup,
            companiesGroup,
            projectsGroup,
        ]
        var nodesByID: [String: NotesWikiNode] = [:]
        func indexNodes(_ nodes: [NotesWikiNode]) {
            for node in nodes {
                nodesByID[node.id] = node
                indexNodes(node.children)
            }
        }
        indexNodes(roots)

        return NotesWikiSnapshot(
            roots: roots,
            nodes: nodesByID,
            unlinkedNoteIDs: unlinkedIDs,
            otherFolderSubtreeIDs: otherSubtreeIDs
        )
    }
}

struct NotesFolderIndex {
    let folders: [AvedoNoteFolder]
    let byID: [String: AvedoNoteFolder]
    let childIDs: [String: [String]]
    let topIDs: [String]

    init(_ folders: [AvedoNoteFolder]) {
        var byID: [String: AvedoNoteFolder] = [:]
        var ordered: [AvedoNoteFolder] = []
        for folder in folders where !folder.id.isEmpty {
            if byID[folder.id] == nil {
                byID[folder.id] = folder
                ordered.append(folder)
            }
        }
        var childIDs: [String: [String]] = [:]
        var topIDs: [String] = []
        for folder in ordered {
            if let parent = folder.parentID, !parent.isEmpty, parent != folder.id, byID[parent] != nil {
                childIDs[parent, default: []].append(folder.id)
            } else {
                topIDs.append(folder.id)
            }
        }
        self.folders = ordered
        self.byID = byID
        self.childIDs = childIDs
        self.topIDs = topIDs
    }

    func subtreeIDs(of id: String) -> Set<String> {
        var result = Set<String>()
        var stack = [id]
        while let current = stack.popLast() {
            guard result.insert(current).inserted else { continue }
            if let children = childIDs[current] {
                stack.append(contentsOf: children)
            }
        }
        return result
    }
}
