import Foundation

/// Описание инструмента MCP без зависимости от конкретной версии MCP SDK.
/// `inputSchemaJSON` — обычный JSON-объект JSON Schema; адаптеры SDK
/// декодируют его в собственный тип `Value`.
public struct MCPToolDefinition: Sendable, Equatable {
    public let name: String
    public let description: String
    public let inputSchemaJSON: String
    /// `true` у инструментов чтения; write-инструменты доступны только
    /// при включённом в Avedo праве на изменение задач.
    public let readOnly: Bool

    public init(
        name: String,
        description: String,
        inputSchemaJSON: String,
        readOnly: Bool = true
    ) {
        self.name = name
        self.description = description
        self.inputSchemaJSON = inputSchemaJSON
        self.readOnly = readOnly
    }
}

/// Единый контракт инструментов Avedo для всех helper-процессов.
/// Порядок инструментов детерминирован: `tools/list` отдаёт его как есть.
public enum AvedoMCPTools {
    public static let serverName = "avedo-mcp"
    public static let serverVersion = "1.0.0"

    public static let searchToolName = "avedo_search"
    public static let listTasksToolName = "avedo_list_tasks"
    public static let getTaskToolName = "avedo_get_task"
    public static let listProjectsToolName = "avedo_list_projects"
    public static let getProjectToolName = "avedo_get_project"
    public static let listCompaniesToolName = "avedo_list_companies"
    public static let getCompanyToolName = "avedo_get_company"
    public static let listPeopleToolName = "avedo_list_people"
    public static let getPersonToolName = "avedo_get_person"
    public static let createTaskToolName = "avedo_create_task"
    public static let updateTaskToolName = "avedo_update_task"
    public static let moveTaskToolName = "avedo_move_task"
    public static let deleteTaskToolName = "avedo_delete_task"

    /// Фиксированный порядок инструментов в `tools/list`.
    public static let catalog: [MCPToolDefinition] = [
        MCPToolDefinition(
            name: searchToolName,
            description: "Search Avedo tasks, projects, companies, people and decisions. Notes and mail are not searched.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "query": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Text to search for."
                },
                "kinds": {
                  "type": "array",
                  "items": {
                    "type": "string",
                    "enum": ["task", "project", "company", "person", "decision"]
                  },
                  "description": "Restrict results to these kinds; all kinds when omitted."
                },
                "limit": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 20,
                  "default": 8,
                  "description": "Maximum hits per kind."
                }
              },
              "required": ["query"],
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: listTasksToolName,
            description: "List Avedo tasks with status, project, parent and text filters, offset pagination and a limit.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "status": {
                  "type": "string",
                  "enum": ["new", "back", "work", "wait", "done", "open", "closed"],
                  "description": "Task column; open means anything except done, closed means done."
                },
                "project": {
                  "type": "string",
                  "description": "Project or contract branch name (case-insensitive)."
                },
                "parent_id": {
                  "type": "string",
                  "description": "Parent task id; an empty string selects root tasks."
                },
                "query": {
                  "type": "string",
                  "description": "Text matched against task id, title, description and who."
                },
                "offset": {
                  "type": "integer",
                  "minimum": 0,
                  "default": 0,
                  "description": "Number of matching tasks to skip."
                },
                "limit": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 100,
                  "default": 20,
                  "description": "Maximum tasks in the page."
                }
              },
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: getTaskToolName,
            description: "Get one Avedo task card with fields, description, column, quadrant, parent, branches, links and comment count.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Task id."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: listProjectsToolName,
            description: "List Avedo projects and documents from the project tree with optional filters and pagination.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "query": {
                  "type": "string",
                  "description": "Text matched against project title."
                },
                "kind": {
                  "type": "string",
                  "enum": ["contract", "amendment", "appendix", "epic", "work"],
                  "description": "Document kind filter."
                },
                "parent_id": {
                  "type": "string",
                  "description": "Parent project id; an empty string selects top-level projects."
                },
                "offset": {
                  "type": "integer",
                  "minimum": 0,
                  "default": 0
                },
                "limit": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 100,
                  "default": 20
                }
              },
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: getProjectToolName,
            description: "Get one Avedo project or document with participants, roles and direct children.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Project or document id."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: listCompaniesToolName,
            description: "List Avedo companies with optional text and kind filters and pagination.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "query": {
                  "type": "string",
                  "description": "Text matched against company name, kind, email and phone."
                },
                "kind": {
                  "type": "string",
                  "enum": ["customer", "contractor", "vendor", "other"]
                },
                "offset": {
                  "type": "integer",
                  "minimum": 0,
                  "default": 0
                },
                "limit": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 100,
                  "default": 20
                }
              },
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: getCompanyToolName,
            description: "Get one Avedo company with contact details, linked people and projects.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Company id."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: listPeopleToolName,
            description: "List Avedo people with optional text, kind and company filters and pagination.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "query": {
                  "type": "string",
                  "description": "Text matched against person name, kind, email, phone, note and company name."
                },
                "kind": {
                  "type": "string",
                  "enum": ["employee", "contractor", "vendor", "customer", "personal", "other"]
                },
                "company_id": {
                  "type": "string",
                  "description": "Only people linked to this company id."
                },
                "offset": {
                  "type": "integer",
                  "minimum": 0,
                  "default": 0
                },
                "limit": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 100,
                  "default": 20
                }
              },
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: getPersonToolName,
            description: "Get one Avedo person with contact details and company.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Person id."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#
        ),
        MCPToolDefinition(
            name: createTaskToolName,
            description: "Create an Avedo task. Requires task write access in Avedo settings. Returns the created task in the same format as avedo_get_task.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "title": {
                  "type": "string",
                  "minLength": 1,
                  "maxLength": 200,
                  "description": "Task title, 1 to 200 characters after trimming."
                },
                "description": {
                  "type": "string",
                  "maxLength": 10000,
                  "description": "Optional task description, up to 10000 characters."
                },
                "column": {
                  "type": "string",
                  "enum": ["new", "back", "work", "wait", "done"],
                  "default": "new",
                  "description": "Task column."
                },
                "quadrant": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 4,
                  "default": 4,
                  "description": "Task quadrant from 1 to 4."
                },
                "parent_id": {
                  "type": "string",
                  "description": "Optional parent task id; the task is created at the root when omitted."
                },
                "who": {
                  "type": "string",
                  "description": "Optional responsible person text."
                }
              },
              "required": ["title"],
              "additionalProperties": false
            }
            """#,
            readOnly: false
        ),
        MCPToolDefinition(
            name: updateTaskToolName,
            description: "Update an Avedo task title, description, column, quadrant or parent. Requires task write access in Avedo settings. Does not delete tasks. Returns the updated task in the same format as avedo_get_task.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Task id."
                },
                "title": {
                  "type": "string",
                  "minLength": 1,
                  "maxLength": 200,
                  "description": "New title, 1 to 200 characters after trimming."
                },
                "description": {
                  "type": "string",
                  "maxLength": 10000,
                  "description": "New description, up to 10000 characters; an empty string clears it."
                },
                "column": {
                  "type": "string",
                  "enum": ["new", "back", "work", "wait", "done"],
                  "description": "New task column; done closes the task and any other column reopens it."
                },
                "quadrant": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 4,
                  "description": "New quadrant from 1 to 4."
                },
                "parent_id": {
                  "type": ["string", "null"],
                  "description": "New parent task id; null or an empty string removes the parent, omission leaves it unchanged."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#,
            readOnly: false
        ),
        MCPToolDefinition(
            name: moveTaskToolName,
            description: "Move an Avedo task to another column, quadrant or parent without changing its title or description. Requires task write access in Avedo settings. Returns the task in the same format as avedo_get_task.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Task id."
                },
                "column": {
                  "type": "string",
                  "enum": ["new", "back", "work", "wait", "done"],
                  "description": "New task column; done closes the task and any other column reopens it."
                },
                "quadrant": {
                  "type": "integer",
                  "minimum": 1,
                  "maximum": 4,
                  "description": "New quadrant from 1 to 4."
                },
                "parent_id": {
                  "type": ["string", "null"],
                  "description": "New parent task id; null or an empty string removes the parent."
                }
              },
              "required": ["id"],
              "additionalProperties": false,
              "anyOf": [
                {"required": ["column"]},
                {"required": ["quadrant"]},
                {"required": ["parent_id"]}
              ],
              "minProperties": 2
            }
            """#,
            readOnly: false
        ),
        MCPToolDefinition(
            name: deleteTaskToolName,
            description: "Delete an Avedo task; its subtasks become root tasks. Single undo step. Requires task write access in Avedo settings. Returns the deleted task in the same format as avedo_get_task.",
            inputSchemaJSON: #"""
            {
              "type": "object",
              "properties": {
                "id": {
                  "type": "string",
                  "minLength": 1,
                  "description": "Task id."
                }
              },
              "required": ["id"],
              "additionalProperties": false
            }
            """#,
            readOnly: false
        ),
    ]

    public static var toolNames: [String] {
        catalog.map(\.name)
    }

    public static func definition(named name: String) -> MCPToolDefinition? {
        catalog.first { $0.name == name }
    }
}
