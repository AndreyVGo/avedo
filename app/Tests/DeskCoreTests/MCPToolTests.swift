import Foundation
import Testing
@testable import DeskCore

@MainActor
private func makeMCPModel() -> DeskModel {
    var snapshot = DeskSnapshot.empty
    snapshot.cards = [
        WorkCard(
            id: "T-1",
            title: "Договор с подрядчиком",
            column: .work,
            quadrant: 1,
            parentID: "T-0",
            who: "Иван Петров",
            comments: 2,
            description: "Подписать договор",
            branches: [TaskBranch(kind: .project, name: "Проект Альфа")],
            mail: [TaskMail(id: "M-1", title: "Тема письма")],
            notes: [TaskNoteLink(noteID: "N-1", title: "Заметка")],
            artifacts: [ArtifactLink(id: "A-1", title: "Файл")],
            customFields: ["f1": "значение"]
        ),
        WorkCard(id: "T-2", title: "Закрытая задача", column: .done, quadrant: 2, closed: "2026-12-01"),
        WorkCard(id: "T-3", title: "Без совпадений", column: .new, quadrant: 4),
        WorkCard(id: "T-0", title: "Родитель задачи", column: .new, quadrant: 1),
    ]
    snapshot.decisions = [
        Decision(
            id: "D-1",
            group: .manage,
            kind: "Выбрать",
            title: "Договор или приложение",
            options: ["Договор", "Приложение"]
        ),
    ]
    snapshot.companies = [
        Company(
            id: "C-1",
            name: "Альфа",
            kind: .customer,
            email: "sales@alpha.example",
            phone: "+7 100",
            note: "заметка компании"
        ),
    ]
    snapshot.people = [
        Person(
            id: "P-1",
            name: "Иван Петров",
            kind: .employee,
            email: "ivan@alpha.example",
            phone: "+7 200",
            note: "заметка контакта",
            companyID: "C-1"
        ),
    ]
    snapshot.contracts = [
        ContractNode(
            id: "PRJ-1",
            kind: .contract,
            title: "Договор поставки",
            participants: [
                ProjectParticipant(kind: .company, entityID: "C-1", role: .customer),
                ProjectParticipant(kind: .person, entityID: "P-1", role: .employee),
            ],
            children: [
                ContractNode(id: "PRJ-1-A", kind: .amendment, title: "Доп. соглашение"),
            ]
        ),
    ]
    let model = DeskModel(snapshot: snapshot, store: nil)
    model.taskFields = [TaskFieldDefinition(id: "f1", title: "Поле", kind: .text)]
    return model
}

@MainActor
private func mcpCall(
    _ model: DeskModel,
    _ tool: String,
    _ arguments: [String: Any] = [:]
) -> (ok: Bool, result: [String: Any]?, code: String?, message: String?) {
    let outcome = model.mcpHandle(
        MCPAPIRequest(
            version: 1,
            id: "1",
            method: MCPWireConstants.methodCall,
            tool: tool,
            arguments: arguments
        )
    )
    return (
        outcome.isSuccess,
        outcome.result as? [String: Any],
        outcome.errorCode,
        outcome.errorMessage
    )
}

@MainActor
struct MCPToolTests {
    @Test func searchCoversAllowedKindsOnlyAndFiltersKinds() throws {
        let model = makeMCPModel()
        let all = mcpCall(model, "avedo_search", ["query": "договор"])
        #expect(all.ok)
        let groups = try #require(all.result?["groups"] as? [[String: Any]])
        let kinds = groups.compactMap { $0["kind"] as? String }
        #expect(kinds == ["task", "project", "decision"])
        #expect(!kinds.contains("note"))
        #expect(!kinds.contains("mail"))

        let onlyTasks = mcpCall(model, "avedo_search", ["query": "договор", "kinds": ["task"]])
        let taskGroups = try #require(onlyTasks.result?["groups"] as? [[String: Any]])
        #expect(taskGroups.count == 1)
        #expect(taskGroups[0]["kind"] as? String == "task")

        let limited = mcpCall(model, "avedo_search", ["query": "договор", "limit": 1])
        let limitedGroups = try #require(limited.result?["groups"] as? [[String: Any]])
        for group in limitedGroups {
            let hits = try #require(group["hits"] as? [[String: Any]])
            #expect(hits.count <= 1)
        }

        let badLimit = mcpCall(model, "avedo_search", ["query": "договор", "limit": 21])
        #expect(badLimit.code == "invalid_arguments")
        let badKind = mcpCall(model, "avedo_search", ["query": "договор", "kinds": ["note"]])
        #expect(badKind.code == "invalid_arguments")
        let emptyQuery = mcpCall(model, "avedo_search", ["query": "   "])
        #expect(emptyQuery.code == "invalid_arguments")
    }

    @Test func listTasksFiltersAndPaginates() throws {
        let model = makeMCPModel()

        let open = mcpCall(model, "avedo_list_tasks", ["status": "open"])
        let openItems = try #require(open.result?["items"] as? [[String: Any]])
        #expect(open.result?["total"] as? Int == 3)
        #expect(!openItems.contains { $0["id"] as? String == "T-2" })

        let closed = mcpCall(model, "avedo_list_tasks", ["status": "closed"])
        let closedItems = try #require(closed.result?["items"] as? [[String: Any]])
        #expect(closedItems.map { $0["id"] as? String } == ["T-2"])

        let byProject = mcpCall(model, "avedo_list_tasks", ["project": "проект альфа"])
        let projectItems = try #require(byProject.result?["items"] as? [[String: Any]])
        #expect(projectItems.map { $0["id"] as? String } == ["T-1"])

        let roots = mcpCall(model, "avedo_list_tasks", ["parent_id": ""])
        let rootItems = try #require(roots.result?["items"] as? [[String: Any]])
        #expect(rootItems.contains { $0["id"] as? String == "T-0" })
        #expect(!rootItems.contains { $0["id"] as? String == "T-1" })

        let children = mcpCall(model, "avedo_list_tasks", ["parent_id": "T-0"])
        let childItems = try #require(children.result?["items"] as? [[String: Any]])
        #expect(childItems.map { $0["id"] as? String } == ["T-1"])

        let query = mcpCall(model, "avedo_list_tasks", ["query": "родитель"])
        let queryItems = try #require(query.result?["items"] as? [[String: Any]])
        #expect(queryItems.map { $0["id"] as? String } == ["T-0"])

        let firstPage = mcpCall(model, "avedo_list_tasks", ["offset": 0, "limit": 2])
        let firstItems = try #require(firstPage.result?["items"] as? [[String: Any]])
        #expect(firstItems.count == 2)
        #expect(firstPage.result?["total"] as? Int == 4)
        #expect(firstPage.result?["has_more"] as? Bool == true)

        let secondPage = mcpCall(model, "avedo_list_tasks", ["offset": 2, "limit": 2])
        let secondItems = try #require(secondPage.result?["items"] as? [[String: Any]])
        #expect(secondItems.count == 2)
        #expect(secondPage.result?["has_more"] as? Bool == false)

        #expect(mcpCall(model, "avedo_list_tasks", ["limit": 101]).code == "invalid_arguments")
        #expect(mcpCall(model, "avedo_list_tasks", ["offset": -1]).code == "invalid_arguments")
        #expect(mcpCall(model, "avedo_list_tasks", ["status": "bogus"]).code == "invalid_arguments")
    }

    @Test func getTaskReturnsCardWithoutOtherSecrets() throws {
        let model = makeMCPModel()
        let response = mcpCall(model, "avedo_get_task", ["id": "T-1"])
        #expect(response.ok)
        let result = try #require(response.result)
        #expect(result["id"] as? String == "T-1")
        #expect(result["title"] as? String == "Договор с подрядчиком")
        #expect(result["description"] as? String == "Подписать договор")
        #expect(result["column"] as? String == "work")
        #expect(result["quadrant"] as? Int == 1)
        #expect(result["parent_id"] as? String == "T-0")
        #expect(result["comments"] as? Int == 2)
        let branches = try #require(result["branches"] as? [[String: Any]])
        #expect(branches.first?["kind"] as? String == "project")
        #expect(branches.first?["name"] as? String == "Проект Альфа")
        let fields = try #require(result["custom_fields"] as? [[String: Any]])
        #expect(fields.first?["name"] as? String == "Поле")
        #expect(fields.first?["value"] as? String == "значение")
        let links = try #require(result["links"] as? [String: Any])
        #expect(links["mail"] as? [String] == ["M-1"])
        #expect(links["notes"] as? [String] == ["N-1"])
        #expect(links["artifacts"] as? [String] == ["A-1"])
        // Тема письма и название заметки в ответ не попадают.
        let encoded = String(decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self)
        #expect(!encoded.contains("Тема письма"))
        #expect(!encoded.contains("Заметка"))

        #expect(mcpCall(model, "avedo_get_task", ["id": "T-404"]).code == "not_found")
        #expect(mcpCall(model, "avedo_get_task", [:]).code == "invalid_arguments")
    }

    @Test func projectsCompaniesAndPeopleAreReadable() throws {
        let model = makeMCPModel()

        let projects = mcpCall(model, "avedo_list_projects")
        let projectItems = try #require(projects.result?["items"] as? [[String: Any]])
        #expect(projectItems.map { $0["id"] as? String } == ["PRJ-1", "PRJ-1-A"])
        #expect(projectItems[1]["parent_id"] as? String == "PRJ-1")

        let project = mcpCall(model, "avedo_get_project", ["id": "PRJ-1"])
        let projectResult = try #require(project.result)
        let participants = try #require(projectResult["participants"] as? [[String: Any]])
        #expect(participants.count == 2)
        #expect(participants[0]["name"] as? String == "Альфа")
        #expect(participants[1]["name"] as? String == "Иван Петров")
        let children = try #require(projectResult["children"] as? [[String: Any]])
        #expect(children.first?["id"] as? String == "PRJ-1-A")
        #expect(mcpCall(model, "avedo_get_project", ["id": "PRJ-404"]).code == "not_found")

        let companies = mcpCall(model, "avedo_list_companies", ["query": "альфа"])
        let companyItems = try #require(companies.result?["items"] as? [[String: Any]])
        #expect(companyItems.count == 1)
        #expect(companyItems[0]["id"] as? String == "C-1")
        let company = mcpCall(model, "avedo_get_company", ["id": "C-1"])
        let companyResult = try #require(company.result)
        #expect(companyResult["note"] as? String == "заметка компании")
        let linkedPeople = try #require(companyResult["people"] as? [[String: Any]])
        #expect(linkedPeople.first?["name"] as? String == "Иван Петров")
        let linkedProjects = try #require(companyResult["projects"] as? [[String: Any]])
        #expect(linkedProjects.first?["id"] as? String == "PRJ-1")
        #expect(mcpCall(model, "avedo_get_company", ["id": "C-404"]).code == "not_found")

        let people = mcpCall(model, "avedo_list_people", ["company_id": "C-1"])
        let personItems = try #require(people.result?["items"] as? [[String: Any]])
        #expect(personItems.count == 1)
        #expect(personItems[0]["company_name"] as? String == "Альфа")
        let person = mcpCall(model, "avedo_get_person", ["id": "P-1"])
        let personResult = try #require(person.result)
        #expect(personResult["note"] as? String == "заметка контакта")
        #expect(personResult["company_name"] as? String == "Альфа")
        #expect(mcpCall(model, "avedo_get_person", ["id": "P-404"]).code == "not_found")
    }

    @Test func unknownToolAndRestoreAreStructuredErrors() throws {
        let model = makeMCPModel()
        let unknown = mcpCall(model, "avedo_create_task", ["title": "нельзя"])
        #expect(unknown.code == "unknown_tool")

        model.beginStoreRestore()
        let restore = mcpCall(model, "avedo_list_tasks")
        #expect(restore.code == "unavailable")
        model.finishStoreRestore()
    }

    @Test func mcpSettingDefaultsOffAndPersistsInSnapshot() throws {
        let model = makeMCPModel()
        #expect(!model.mcpEnabled)
        #expect(model.mcpStatus == .off)
        model.mcpEnabled = true
        #expect(model.snapshot.settings.mcpEnabled)
        model.setMCPStatus(.running)
        #expect(model.mcpStatus == .running)
    }

    @Test func clientConfigurationUsesBundleHelperPath() throws {
        let bundle = URL(fileURLWithPath: "/Applications/Avedo.app", isDirectory: true)
        let helper = MCPConfiguration.helperPath(bundleURL: bundle)
        #expect(helper == "/Applications/Avedo.app/Contents/Helpers/avedo-mcp")
        let json = MCPConfiguration.clientJSON(helperPath: helper)
        let object = try #require(
            try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        let servers = try #require(object["mcpServers"] as? [String: Any])
        let avedo = try #require(servers["avedo"] as? [String: Any])
        #expect(avedo["command"] as? String == helper)
        #expect(avedo["args"] as? [String] == [])
    }

    @Test func clientConfigurationBuildsBothHelperVariants() throws {
        let bundle = URL(fileURLWithPath: "/Applications/Avedo.app", isDirectory: true)
        #expect(MCPConfiguration.Helper.allCases == [.modern, .legacy])
        #expect(
            MCPConfiguration.legacyHelperPath(bundleURL: bundle)
                == "/Applications/Avedo.app/Contents/Helpers/avedo-mcp-legacy"
        )
        for helper in MCPConfiguration.Helper.allCases {
            let path = MCPConfiguration.helperPath(bundleURL: bundle, variant: helper)
            #expect(path.hasSuffix(helper.relativePath))
            let json = MCPConfiguration.clientJSON(bundleURL: bundle, variant: helper)
            let object = try #require(
                try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
            )
            let servers = try #require(object["mcpServers"] as? [String: Any])
            let avedo = try #require(servers["avedo"] as? [String: Any])
            #expect(avedo["command"] as? String == path)
            #expect(avedo["args"] as? [String] == [])
        }
        #expect(
            MCPConfiguration.clientJSON(bundleURL: bundle, variant: .legacy)
                .contains("/Applications/Avedo.app/Contents/Helpers/avedo-mcp-legacy")
        )
        #expect(
            MCPConfiguration.clientJSON(bundleURL: bundle, variant: .modern)
                .contains("/Applications/Avedo.app/Contents/Helpers/avedo-mcp\"")
        )
    }

    @Test func helperVariantsExposeOSAvailabilityAndUIStrings() throws {
        let modern = MCPConfiguration.Helper.modern
        let legacy = MCPConfiguration.Helper.legacy
        #expect(modern.titleKey == "Современный · macOS 15+")
        #expect(legacy.titleKey == "Совместимый · macOS 13+")
        #expect(modern.unavailableKey == "Требуется macOS 15")
        #expect(legacy.unavailableKey == nil)
        #expect(!modern.isAvailable(onMacOSMajor: 14))
        #expect(modern.isAvailable(onMacOSMajor: 15))
        #expect(legacy.isAvailable(onMacOSMajor: 13))
        #expect(legacy.isAvailable(onMacOSMajor: 15))
        #expect(modern.accessibilityIdentifier == "mcp-variant-modern")
        #expect(legacy.accessibilityIdentifier == "mcp-variant-legacy")
        #expect(modern.copyAccessibilityIdentifier == "mcp-copy-config")
        #expect(legacy.copyAccessibilityIdentifier == "mcp-copy-legacy-config")
    }
}
