import Foundation
import UniformTypeIdentifiers

/// Область просмотра раздела «Артефакты»: ветка дерева слева.
public enum ArtifactScope: Hashable, Sendable {
    case all
    case unlinked
    case companies
    case company(String)
    case unownedProjects
    case project(String)
    case tasks
    case task(String)

    /// Стабильный ключ для состояния раскрытия и идентификаторов строк.
    public var key: String {
        switch self {
        case .all: "all"
        case .unlinked: "unlinked"
        case .companies: "companies"
        case .company(let id): "company:\(id)"
        case .unownedProjects: "unowned-projects"
        case .project(let id): "project:\(id)"
        case .tasks: "tasks"
        case .task(let id): "task:\(id)"
        }
    }
}

/// Фильтр по типу файла в списке артефактов.
public enum ArtifactTypeFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case pdf
    case spreadsheet
    case image
    case text
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: deskLocalized("Все типы")
        case .pdf: "PDF"
        case .spreadsheet: deskLocalized("Таблицы")
        case .image: deskLocalized("Изображения")
        case .text: deskLocalized("Текст")
        case .other: deskLocalized("Другое")
        }
    }

    public func matches(kind: String?, path: String, title: String = "") -> Bool {
        if self == .all { return true }
        let resolved: UTType?
        if let kind, !kind.isEmpty, let type = UTType(kind) {
            resolved = type
        } else {
            let ext = (path as NSString).pathExtension
            if !ext.isEmpty, let type = UTType(filenameExtension: ext) {
                resolved = type
            } else {
                let titleExtension = (title as NSString).pathExtension
                resolved = titleExtension.isEmpty ? nil : UTType(filenameExtension: titleExtension)
            }
        }
        guard let type = resolved else { return self == .other }
        switch self {
        case .all:
            return true
        case .pdf:
            return type.conforms(to: .pdf)
        case .spreadsheet:
            return type.conforms(to: .spreadsheet)
        case .image:
            return type.conforms(to: .image)
        case .text:
            return type.conforms(to: .plainText) || type.conforms(to: .text)
        case .other:
            if type.conforms(to: .pdf) || type.conforms(to: .spreadsheet)
                || type.conforms(to: .image) || type.conforms(to: .plainText)
                || type.conforms(to: .text) {
                return false
            }
            return true
        }
    }
}

/// Фильтр доступности файла в списке артефактов.
public enum ArtifactAvailabilityFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case available
    case missing

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: deskLocalized("Все")
        case .available: deskLocalized("Доступны")
        case .missing: deskLocalized("Пропали")
        }
    }
}

/// Производный снимок артефактов по компаниям, проектам и задачам.
/// Ничего не хранит в данных: строится из компаний, дерева проектов,
/// задач и локального реестра артефактов.
public struct ArtifactSpace: Equatable, Sendable {
    public struct Context: Hashable, Sendable {
        public var companyID: String?
        public var companyName: String?
        public var projectID: String?
        public var projectTitle: String?
        public var nodeTitle: String?
        public var taskID: String?
        public var taskTitle: String?

        public init(
            companyID: String? = nil,
            companyName: String? = nil,
            projectID: String? = nil,
            projectTitle: String? = nil,
            nodeTitle: String? = nil,
            taskID: String? = nil,
            taskTitle: String? = nil
        ) {
            self.companyID = companyID
            self.companyName = companyName
            self.projectID = projectID
            self.projectTitle = projectTitle
            self.nodeTitle = nodeTitle
            self.taskID = taskID
            self.taskTitle = taskTitle
        }
    }

    public struct Entry: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var kind: String?
        public var path: String
        public var size: Int64?
        public var modified: Double?
        public var added: Double
        public var contexts: [Context]
        /// Файл доступен на диске по пути или закладке реестра.
        public var isAvailable: Bool
    }

    public struct CompanyBranch: Identifiable, Equatable, Sendable {
        public var id: String
        public var name: String
        public var projects: [ProjectBranch]
        public var count: Int
    }

    public struct ProjectBranch: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var companyID: String?
        public var count: Int
    }

    public struct TaskBranch: Identifiable, Equatable, Sendable {
        public var id: String
        public var title: String
        public var count: Int
    }

    public var entries: [Entry]
    public var companies: [CompanyBranch]
    public var unownedProjects: [ProjectBranch]
    public var tasks: [TaskBranch]

    public var allCount: Int { entries.count }
    public var uncategorizedCount: Int { entries.filter { $0.contexts.isEmpty }.count }
    public var companiesCount: Int { entries.filter { entry in entry.contexts.contains { $0.companyID != nil } }.count }
    public var unownedProjectsCount: Int { entries.filter { entry in entry.contexts.contains { $0.projectID != nil && $0.companyID == nil } }.count }
    public var tasksCount: Int { entries.filter { entry in entry.contexts.contains { $0.taskID != nil } }.count }
    public var missingCount: Int { entries.filter { !$0.isAvailable }.count }

    /// Записи для выбранной области с учётом поиска, фильтра типа и доступности.
    public func entries(
        for scope: ArtifactScope,
        query: String = "",
        type: ArtifactTypeFilter = .all,
        availability: ArtifactAvailabilityFilter = .all
    ) -> [Entry] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return entries.filter { entry in
            guard matches(entry: entry, scope: scope) else { return false }
            guard type.matches(kind: entry.kind, path: entry.path, title: entry.title) else { return false }
            switch availability {
            case .all:
                break
            case .available:
                guard entry.isAvailable else { return false }
            case .missing:
                guard !entry.isAvailable else { return false }
            }
            guard !trimmed.isEmpty else { return true }
            let haystack = [
                entry.title,
                entry.kind ?? "",
                entry.path,
            ] + contexts(for: entry, in: scope).flatMap { context in
                [
                    context.companyName ?? "",
                    context.projectTitle ?? "",
                    context.nodeTitle ?? "",
                    context.taskID ?? "",
                    context.taskTitle ?? "",
                ]
            }
            return haystack.joined(separator: " ").lowercased().contains(trimmed)
        }
    }

    /// Счётчики фильтра доступности в области с учётом поиска и типа.
    /// Сам фильтр доступности в счётчики не входит.
    public func availabilityCounts(
        for scope: ArtifactScope,
        query: String = "",
        type: ArtifactTypeFilter = .all
    ) -> (all: Int, available: Int, missing: Int) {
        let base = entries(for: scope, query: query, type: type)
        let missing = base.filter { !$0.isAvailable }.count
        return (base.count, base.count - missing, missing)
    }

    /// Контексты записи внутри выбранной области — для подписи строки.
    public func contexts(for entry: Entry, in scope: ArtifactScope) -> [Context] {
        switch scope {
        case .all:
            return entry.contexts
        case .unlinked:
            return []
        case .companies:
            return entry.contexts.filter { $0.companyID != nil }
        case .company(let id):
            return entry.contexts.filter { $0.companyID == id }
        case .unownedProjects:
            return entry.contexts.filter { $0.projectID != nil && $0.companyID == nil }
        case .project(let id):
            return entry.contexts.filter { $0.projectID == id }
        case .tasks:
            return entry.contexts.filter { $0.taskID != nil }
        case .task(let id):
            return entry.contexts.filter { $0.taskID == id }
        }
    }

    private func matches(entry: Entry, scope: ArtifactScope) -> Bool {
        switch scope {
        case .all:
            return true
        case .unlinked:
            return entry.contexts.isEmpty
        case .companies:
            return entry.contexts.contains { $0.companyID != nil }
        case .company(let id):
            return entry.contexts.contains { $0.companyID == id }
        case .unownedProjects:
            return entry.contexts.contains { $0.projectID != nil && $0.companyID == nil }
        case .project(let id):
            return entry.contexts.contains { $0.projectID == id }
        case .tasks:
            return entry.contexts.contains { $0.taskID != nil }
        case .task(let id):
            return entry.contexts.contains { $0.taskID == id }
        }
    }

    // MARK: - Построение

    public static func build(
        companies: [Company],
        contracts: [ContractNode],
        cards: [WorkCard],
        registry: ArtifactsMap
    ) -> ArtifactSpace {
        let companyNames = Dictionary(uniqueKeysWithValues: companies.map { ($0.id, $0.name) })
        var entriesByID: [String: Entry] = [:]
        var projectOrder: [String] = []
        var projectMeta: [String: ProjectMeta] = [:]

        func ensure(_ link: ArtifactLink) -> String? {
            let id = link.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty else { return nil }
            if entriesByID[id] == nil {
                let record = registry.entries[id]
                let fallback = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
                entriesByID[id] = Entry(
                    id: id,
                    title: record?.title ?? (fallback.isEmpty ? id : fallback),
                    kind: record?.kind,
                    path: record?.path ?? "",
                    size: record?.size,
                    modified: record?.modified,
                    added: record?.added ?? 0,
                    contexts: [],
                    isAvailable: registry.resolve(id: id) != nil
                )
            }
            return id
        }

        func addContext(_ link: ArtifactLink, _ context: Context) {
            guard let id = ensure(link) else { return }
            if entriesByID[id]?.contexts.contains(context) == false {
                entriesByID[id]?.contexts.append(context)
            }
        }

        func visit(_ node: ContractNode, root: ContractNode, companyID: String?) {
            // Компания проекта всегда берётся из корня: узел не может
            // перевести артефакт в другую компанию, даже если в файле у него
            // остался устаревший companyID.
            let context = Context(
                companyID: companyID,
                companyName: companyID.flatMap { companyNames[$0] },
                projectID: root.id,
                projectTitle: root.title,
                nodeTitle: node.id == root.id ? nil : node.title
            )
            for link in node.artifacts {
                addContext(link, context)
            }
            for child in node.children {
                visit(child, root: root, companyID: companyID)
            }
        }

        for contract in contracts {
            let rootCompanyID = contract.companyID.flatMap { companyNames[$0] != nil ? $0 : nil }
            projectOrder.append(contract.id)
            projectMeta[contract.id] = ProjectMeta(
                title: contract.title,
                companyID: rootCompanyID
            )
            visit(contract, root: contract, companyID: rootCompanyID)
        }

        for card in cards {
            let context = Context(taskID: card.id, taskTitle: card.title)
            for link in card.artifacts {
                addContext(link, context)
            }
        }

        // Записи реестра, на которые больше никто не ссылается.
        for record in registry.entries.values {
            if entriesByID[record.id] == nil {
                entriesByID[record.id] = Entry(
                    id: record.id,
                    title: record.title,
                    kind: record.kind,
                    path: record.path,
                    size: record.size,
                    modified: record.modified,
                    added: record.added,
                    contexts: [],
                    isAvailable: registry.resolve(id: record.id) != nil
                )
            }
        }

        let sortedEntries = entriesByID.values.sorted { lhs, rhs in
            let lm = lhs.modified ?? lhs.added
            let rm = rhs.modified ?? rhs.added
            if lm != rm { return lm > rm }
            let order = lhs.title.localizedStandardCompare(rhs.title)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.id < rhs.id
        }

        let allEntries = Array(sortedEntries)
        var projectCounts: [String: Int] = [:]
        var companyCounts: [String: Int] = [:]
        var taskCounts: [String: Int] = [:]
        for entry in allEntries {
            var seenProjects = Set<String>()
            var seenCompanies = Set<String>()
            var seenTasks = Set<String>()
            for context in entry.contexts {
                if let projectID = context.projectID, seenProjects.insert(projectID).inserted {
                    projectCounts[projectID, default: 0] += 1
                }
                if let companyID = context.companyID, seenCompanies.insert(companyID).inserted {
                    companyCounts[companyID, default: 0] += 1
                }
                if let taskID = context.taskID, seenTasks.insert(taskID).inserted {
                    taskCounts[taskID, default: 0] += 1
                }
            }
        }

        var projectsByCompany: [String: [ProjectBranch]] = [:]
        var unownedProjects: [ProjectBranch] = []
        for projectID in projectOrder {
            guard let meta = projectMeta[projectID],
                  let count = projectCounts[projectID], count > 0 else {
                continue
            }
            let branch = ProjectBranch(
                id: projectID,
                title: meta.title,
                companyID: meta.companyID,
                count: count
            )
            if let companyID = meta.companyID {
                projectsByCompany[companyID, default: []].append(branch)
            } else {
                unownedProjects.append(branch)
            }
        }

        let companyBranches = companies.compactMap { company -> CompanyBranch? in
            let count = companyCounts[company.id] ?? 0
            guard count > 0 else { return nil }
            return CompanyBranch(
                id: company.id,
                name: company.name,
                projects: projectsByCompany[company.id] ?? [],
                count: count
            )
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

        let taskBranches = cards.compactMap { card -> TaskBranch? in
            guard let count = taskCounts[card.id], count > 0 else { return nil }
            return TaskBranch(id: card.id, title: card.title, count: count)
        }

        return ArtifactSpace(
            entries: allEntries,
            companies: companyBranches,
            unownedProjects: unownedProjects,
            tasks: taskBranches
        )
    }

    private struct ProjectMeta {
        var title: String
        var companyID: String?
    }
}

/// Кэш производного снимка по версиям модели и реестру артефактов.
struct ArtifactSpaceCache {
    var cardsVersion: Int
    var contractsVersion: Int
    var companiesVersion: Int
    var map: ArtifactsMap
    var snapshot: ArtifactSpace
}
