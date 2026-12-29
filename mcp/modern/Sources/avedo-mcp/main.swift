import Foundation
import MCP
import AvedoMCPShared

/// Тонкий адаптер MCP Swift SDK 1.0 к общему контракту `AvedoMCPShared`.
/// Вся бизнес-логика и данные остаются в приложении Avedo: helper только
/// переводит `tools/list`/`tools/call` в запросы локального Unix socket API.
let client = MCPLocalAPIClient()

func schemaValue(_ json: String) -> Value {
    guard let data = json.data(using: .utf8),
          let value = try? JSONDecoder().decode(Value.self, from: data) else {
        return ["type": "object"]
    }
    return value
}

func callTool(name: String, arguments: [String: Value]) async -> CallTool.Result {
    do {
        let argumentsData = try JSONEncoder().encode(arguments)
        let result = try await Task.detached(priority: .userInitiated) {
            try client.call(tool: name, argumentsJSON: argumentsData)
        }.value
        let resultData = try MCPWireCoding.jsonData(result)
        let text = String(decoding: resultData, as: UTF8.self)
        let structured = try JSONDecoder().decode(Value.self, from: resultData)
        return CallTool.Result(content: [.text(text)], structuredContent: structured, isError: false)
    } catch let error as MCPClientError {
        return .text(error.errorDescription ?? "Avedo MCP error", isError: true)
    } catch {
        return .text("Avedo MCP error: \(error.localizedDescription)", isError: true)
    }
}

let server = Server(name: AvedoMCPTools.serverName, version: AvedoMCPTools.serverVersion)

for definition in AvedoMCPTools.catalog {
    let schema = schemaValue(definition.inputSchemaJSON)
    let annotations: Tool.Annotations = definition.readOnly
        ? [.readOnly, .nonDestructive, .idempotent, .closedWorld]
        : [.readOnly(false), .nonDestructive, .idempotent(false), .closedWorld]
    await server.addTool(
        Tool(
            name: definition.name,
            description: definition.description,
            inputSchema: schema,
            annotations: annotations
        )
    ) { arguments, _ in
        await callTool(name: definition.name, arguments: arguments)
    }
}

do {
    try await server.start(transport: StdioTransport())
    try await server.waitUntilFinished()
    exit(0)
} catch {
    FileHandle.standardError.write(Data("avedo-mcp: \(error)\n".utf8))
    exit(1)
}
