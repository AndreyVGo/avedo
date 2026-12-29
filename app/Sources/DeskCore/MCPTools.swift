import Foundation

struct MCPToolFailure: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }
}

@MainActor
extension DeskModel {
    /// Точка входа локального API: исполняется на главном акторе.
    /// v1 — только чтение; запись не выполняется и Store не трогается.
    public func mcpHandle(_ request: MCPAPIRequest) -> MCPAPIOutcome {
        guard request.method == MCPWireConstants.methodCall else {
            return .failure(
                MCPWireErrorCode.invalidRequest,
                deskLocalized("Ожидается вызов инструмента.")
            )
        }
        guard let tool = request.tool, !tool.isEmpty else {
            return .failure(
                MCPWireErrorCode.invalidRequest,
                deskLocalized("Не указан инструмент.")
            )
        }
        guard !storeRestoreInProgress else {
            return .failure(
                MCPWireErrorCode.unavailable,
                deskLocalized("Данные Avedo восстанавливаются. Повторите позже.")
            )
        }
        let args = MCPArgumentReader(request.arguments)
        do {
            let value: Any
            switch tool {
            case "avedo_search":
                value = try mcpSearch(args)
            case "avedo_list_tasks":
                value = try mcpListTasks(args)
            case "avedo_get_task":
                value = try mcpGetTask(args)
            case "avedo_list_projects":
                value = try mcpListProjects(args)
            case "avedo_get_project":
                value = try mcpGetProject(args)
            case "avedo_list_companies":
                value = try mcpListCompanies(args)
            case "avedo_get_company":
                value = try mcpGetCompany(args)
            case "avedo_list_people":
                value = try mcpListPeople(args)
            case "avedo_get_person":
                value = try mcpGetPerson(args)
            default:
                return .failure(
                    MCPWireErrorCode.unknownTool,
                    String(format: deskLocalized("Неизвестный инструмент: %@"), tool)
                )
            }
            guard JSONSerialization.isValidJSONObject(value) else {
                return .failure(
                    MCPWireErrorCode.internalError,
                    deskLocalized("Внутренняя ошибка подготовки ответа MCP.")
                )
            }
            return .ok(value)
        } catch let error as MCPArgumentError {
            return .failure(MCPWireErrorCode.invalidArguments, error.message)
        } catch let error as MCPToolFailure {
            return .failure(error.code, error.message)
        } catch {
            return .failure(
                MCPWireErrorCode.internalError,
                String(format: deskLocalized("Ошибка MCP: %@"), error.localizedDescription)
            )
        }
    }

    // MARK: - Поиск

    private func mcpSearch(_ args: MCPArgumentReader) throws -> Any {
        let query = try args.requiredString("query")
        let limit = try args.int("limit") ?? 8
        guard (1...20).contains(limit) else {
            throw MCPArgumentError(deskLocalized("Поле «limit» должно быть от 1 до 20."))
        }
        let allowed = ["task", "project", "company", "person", "decision"]
        let selected: Set<String>
        if let kinds = try args.stringArray("kinds") {
            for kind in kinds where !allowed.contains(kind) {
                throw MCPArgumentError(String(format: deskLocalized("Неизвестный вид: %@."), kind))
            }
            selected = Set(kinds)
        } else {
            selected = Set(allowed)
        }
        let needle = GlobalSearchLexicon.normalize(query)
        var groups: [[String: Any]] = []
        func append(_ kind: String, _ hits: [GlobalSearchHit]) {
            guard !hits.isEmpty else { return }
            let items: [[String: Any]] = hits.map { hit in
                [
                    "kind": hit.kind.rawValue,
                    "id": hit.sourceID,
                    "title": hit.title,
                    "excerpt": hit.excerpt,
                ]
            }
            groups.append(["kind": kind, "hits": items])
        }
        if selected.contains("task") {
            append("task", GlobalSearchLexicon.taskHits(cards: cards, needle: needle, limit: limit))
        }
        if selected.contains("project") {
            append(
                "project",
                GlobalSearchLexicon.projectHits(
                    contracts: contracts,
                    companies: companies,
                    people: people,
                    query: needle,
                    limit: limit
                )
            )
        }
        if selected.contains("company") {
            append("company", GlobalSearchLexicon.companyHits(companies: companies, query: needle, limit: limit))
        }
        if selected.contains("person") {
            append(
                "person",
                GlobalSearchLexicon.personHits(people: people, companies: companies, query: needle, limit: limit)
            )
        }
        if selected.contains("decision") {
            append("decision", GlobalSearchLexicon.decisionHits(decisions: decisions, needle: needle, limit: limit))
        }
        return ["query": query, "groups": groups]
    }

    // MARK: - Задачи

    private func mcpListTasks(_ args: MCPArgumentReader) throws -> Any {
        let (offset, limit) = try mcpPaging(args)
        var filtered = cards
        if let status = try args.string("status") {
            switch status {
            case "open":
                filtered = filtered.filter { $0.column != .done }
            case "closed":
                filtered = filtered.filter { $0.column == .done }
            default:
                guard let column = WorkColumn(rawValue: status) else {
                    throw MCPArgumentError(String(format: deskLocalized("Неизвестный статус: %@."), status))
                }
                filtered = filtered.filter { $0.column == column }
            }
        }
        if let project = try args.string("project") {
            let key = project.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty {
                filtered = filtered.filter { card in
                    card.branches.contains { branch in
                        (branch.kind == .project || branch.kind == .contract)
                            && branch.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == key
                    }
                }
            }
        }
        if let parent = try args.string("parent_id") {
            if parent.isEmpty {
                filtered = filtered.filter { $0.parentID == nil }
            } else {
                filtered = filtered.filter { $0.parentID == parent }
            }
        }
        if let query = try args.string("query") {
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !needle.isEmpty {
                filtered = filtered.filter { card in
                    [card.id, card.title, card.description, card.who ?? ""].contains {
                        $0.lowercased().contains(needle)
                    }
                }
            }
        }
        let page = mcpSlice(filtered, offset: offset, limit: limit)
        let items: [[String: Any]] = page.items.map { card in
            [
                "id": card.id,
                "title": card.title,
                "column": card.column.rawValue,
                "quadrant": card.quadrant,
                "parent_id": card.parentID ?? NSNull(),
                "closed": card.closed ?? NSNull(),
                "needs_triage": card.needsTriage,
                "who": card.who ?? NSNull(),
                "comments": card.comments,
            ]
        }
        return [
            "items": items,
            "total": filtered.count,
            "offset": offset,
            "limit": limit,
            "has_more": page.hasMore,
        ]
    }

    private func mcpGetTask(_ args: MCPArgumentReader) throws -> Any {
        let id = try args.requiredString("id")
        guard let card = card(id) else {
            throw MCPToolFailure(MCPWireErrorCode.notFound, deskLocalized("Задача не найдена."))
        }
        let definitions = Dictionary(uniqueKeysWithValues: taskFields.map { ($0.id, $0) })
        let customFields: [[String: Any]] = card.customFields.keys.sorted().map { key in
            let value = card.customFields[key] ?? ""
            if let definition = definitions[key] {
                return [
                    "id": key,
                    "name": definition.title,
                    "kind": definition.kind.rawValue,
                    "value": value,
                ]
            }
            return [
                "id": key,
                "name": key,
                "kind": TaskCustomFieldKind.text.rawValue,
                "value": value,
            ]
        }
        let links: [String: Any] = [
            "mail": card.mail.map(\.id),
            "letters": card.letters.map(\.id),
            "notes": card.notes.map(\.noteID),
            "artifacts": card.artifacts.map(\.id),
        ]
        return [
            "id": card.id,
            "title": card.title,
            "description": card.description,
            "column": card.column.rawValue,
            "quadrant": card.quadrant,
            "parent_id": card.parentID ?? NSNull(),
            "needs_triage": card.needsTriage,
            "who": card.who ?? NSNull(),
            "closed": card.closed ?? NSNull(),
            "comments": card.comments,
            "branches": card.branches.map { ["kind": $0.kind.rawValue, "name": $0.name] },
            "custom_fields": customFields,
            "links": links,
        ]
    }

    // MARK: - Проекты

    private func mcpFlatProjects() -> [(node: ContractNode, parentID: String?)] {
        var result: [(node: ContractNode, parentID: String?)] = []
        func walk(_ nodes: [ContractNode], parent: String?) {
            for node in nodes {
                result.append((node, parent))
                walk(node.children, parent: node.id)
            }
        }
        walk(contracts, parent: nil)
        return result
    }

    private func mcpListProjects(_ args: MCPArgumentReader) throws -> Any {
        let (offset, limit) = try mcpPaging(args)
        var flat = mcpFlatProjects()
        if let query = try args.string("query") {
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !needle.isEmpty {
                flat = flat.filter { $0.node.title.lowercased().contains(needle) }
            }
        }
        if let kind = try args.string("kind") {
            guard let parsed = ContractNodeKind(rawValue: kind) else {
                throw MCPArgumentError(String(format: deskLocalized("Неизвестный вид проекта: %@."), kind))
            }
            flat = flat.filter { $0.node.kind == parsed }
        }
        if let parent = try args.string("parent_id") {
            if parent.isEmpty {
                flat = flat.filter { $0.parentID == nil }
            } else {
                flat = flat.filter { $0.parentID == parent }
            }
        }
        let page = mcpSlice(flat, offset: offset, limit: limit)
        let items: [[String: Any]] = page.items.map { entry in
            [
                "id": entry.node.id,
                "title": entry.node.title,
                "kind": entry.node.kind.rawValue,
                "parent_id": entry.parentID ?? NSNull(),
                "children_count": entry.node.children.count,
                "participants_count": entry.node.participants.count,
            ]
        }
        return [
            "items": items,
            "total": flat.count,
            "offset": offset,
            "limit": limit,
            "has_more": page.hasMore,
        ]
    }

    private func mcpGetProject(_ args: MCPArgumentReader) throws -> Any {
        let id = try args.requiredString("id")
        guard let entry = mcpFlatProjects().first(where: { $0.node.id == id }) else {
            throw MCPToolFailure(MCPWireErrorCode.notFound, deskLocalized("Проект не найден."))
        }
        let node = entry.node
        let participants: [[String: Any]] = node.participants.map { participant in
            let name: String?
            switch participant.kind {
            case .company:
                name = company(participant.entityID)?.name
            case .person:
                name = people.first { $0.id == participant.entityID }?.name
            }
            return [
                "kind": participant.kind.rawValue,
                "id": participant.entityID,
                "role": participant.role.rawValue,
                "name": name ?? NSNull(),
            ]
        }
        return [
            "id": node.id,
            "title": node.title,
            "kind": node.kind.rawValue,
            "parent_id": entry.parentID ?? NSNull(),
            "participants": participants,
            "children": node.children.map {
                ["id": $0.id, "title": $0.title, "kind": $0.kind.rawValue]
            },
            "artifacts": node.artifacts.map(\.id),
        ]
    }

    // MARK: - Компании

    private func mcpListCompanies(_ args: MCPArgumentReader) throws -> Any {
        let (offset, limit) = try mcpPaging(args)
        var filtered = companies
        if let query = try args.string("query") {
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !needle.isEmpty {
                filtered = filtered.filter { item in
                    [item.name, item.kind.title, item.email ?? "", item.phone ?? ""].contains {
                        $0.lowercased().contains(needle)
                    }
                }
            }
        }
        if let kind = try args.string("kind") {
            guard let parsed = CompanyKind(rawValue: kind) else {
                throw MCPArgumentError(String(format: deskLocalized("Неизвестный вид компании: %@."), kind))
            }
            filtered = filtered.filter { $0.kind == parsed }
        }
        let page = mcpSlice(filtered, offset: offset, limit: limit)
        let items: [[String: Any]] = page.items.map { item in
            [
                "id": item.id,
                "name": item.name,
                "kind": item.kind.rawValue,
                "email": item.email ?? NSNull(),
                "phone": item.phone ?? NSNull(),
            ]
        }
        return [
            "items": items,
            "total": filtered.count,
            "offset": offset,
            "limit": limit,
            "has_more": page.hasMore,
        ]
    }

    private func mcpGetCompany(_ args: MCPArgumentReader) throws -> Any {
        let id = try args.requiredString("id")
        guard let item = company(id) else {
            throw MCPToolFailure(MCPWireErrorCode.notFound, deskLocalized("Компания не найдена."))
        }
        let linkedPeople: [[String: Any]] = people
            .filter { $0.companyID == id }
            .map { ["id": $0.id, "name": $0.name] }
        let linkedProjects: [[String: Any]] = mcpFlatProjects()
            .filter { entry in
                entry.node.participants.contains { $0.kind == .company && $0.entityID == id }
            }
            .map { ["id": $0.node.id, "title": $0.node.title] }
        return [
            "id": item.id,
            "name": item.name,
            "kind": item.kind.rawValue,
            "email": item.email ?? NSNull(),
            "phone": item.phone ?? NSNull(),
            "note": item.note ?? NSNull(),
            "people": linkedPeople,
            "projects": linkedProjects,
        ]
    }

    // MARK: - Контакты

    private func mcpListPeople(_ args: MCPArgumentReader) throws -> Any {
        let (offset, limit) = try mcpPaging(args)
        var filtered = people
        if let query = try args.string("query") {
            let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !needle.isEmpty {
                filtered = filtered.filter { person in
                    let companyName = person.companyID.flatMap { company($0)?.name } ?? ""
                    return [
                        person.name,
                        person.kind.title,
                        person.email ?? "",
                        person.phone ?? "",
                        person.note ?? "",
                        companyName,
                    ].contains { $0.lowercased().contains(needle) }
                }
            }
        }
        if let kind = try args.string("kind") {
            guard let parsed = PersonKind(rawValue: kind) else {
                throw MCPArgumentError(String(format: deskLocalized("Неизвестный вид контакта: %@."), kind))
            }
            filtered = filtered.filter { $0.kind == parsed }
        }
        if let companyID = try args.string("company_id") {
            filtered = filtered.filter { $0.companyID == companyID }
        }
        let page = mcpSlice(filtered, offset: offset, limit: limit)
        let items: [[String: Any]] = page.items.map { person in
            let linked = person.companyID.flatMap { company($0) }
            return [
                "id": person.id,
                "name": person.name,
                "kind": person.kind.rawValue,
                "email": person.email ?? NSNull(),
                "phone": person.phone ?? NSNull(),
                "company_id": person.companyID ?? NSNull(),
                "company_name": linked?.name ?? NSNull(),
            ]
        }
        return [
            "items": items,
            "total": filtered.count,
            "offset": offset,
            "limit": limit,
            "has_more": page.hasMore,
        ]
    }

    private func mcpGetPerson(_ args: MCPArgumentReader) throws -> Any {
        let id = try args.requiredString("id")
        guard let person = people.first(where: { $0.id == id }) else {
            throw MCPToolFailure(MCPWireErrorCode.notFound, deskLocalized("Контакт не найден."))
        }
        let linked = person.companyID.flatMap { company($0) }
        let result: [String: Any] = [
            "id": person.id,
            "name": person.name,
            "kind": person.kind.rawValue,
            "email": person.email ?? NSNull(),
            "phone": person.phone ?? NSNull(),
            "note": person.note ?? NSNull(),
            "company_id": person.companyID ?? NSNull(),
            "company_name": linked?.name ?? NSNull(),
        ]
        return result
    }

    // MARK: - Пагинация

    private func mcpPaging(
        _ args: MCPArgumentReader,
        defaultLimit: Int = 20,
        maxLimit: Int = 100
    ) throws -> (offset: Int, limit: Int) {
        let offset = try args.int("offset") ?? 0
        let limit = try args.int("limit") ?? defaultLimit
        guard offset >= 0 else {
            throw MCPArgumentError(deskLocalized("Поле «offset» не может быть отрицательным."))
        }
        guard (1...maxLimit).contains(limit) else {
            throw MCPArgumentError(
                String(format: deskLocalized("Поле «limit» должно быть от 1 до %d."), maxLimit)
            )
        }
        return (offset, limit)
    }

    private func mcpSlice<T>(_ items: [T], offset: Int, limit: Int) -> (items: [T], hasMore: Bool) {
        let start = min(offset, items.count)
        let end = min(start + limit, items.count)
        return (Array(items[start..<end]), end < items.count)
    }
}
