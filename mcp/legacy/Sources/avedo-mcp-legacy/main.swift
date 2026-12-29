import Foundation
import MCP
import AvedoMCPShared

/// Тонкий адаптер MCP Swift SDK 0.12.1 к общему контракту `AvedoMCPShared`.
/// Бизнес-логика и каталог инструментов остаются в приложении и shared:
/// helper только переводит `tools/list`/`tools/call` в запросы локального
/// Unix socket API. SDK 0.12.1 умеет только handshake-протокол (macOS 13+).
let client = MCPLocalAPIClient()

/// Строгое преобразование JSON-значения shared в `Value` SDK 0.12.1.
/// Схемы собираются через `.object`/`.array`, а не подставляются строкой.
func legacyValue(_ value: MCPJSONValue) -> Value {
    switch value {
    case .null:
        return .null
    case .bool(let flag):
        return .bool(flag)
    case .int(let number):
        return .int(number)
    case .double(let number):
        return .double(number)
    case .string(let text):
        return .string(text)
    case .array(let items):
        return .array(items.map(legacyValue))
    case .object(let object):
        var result: [String: Value] = [:]
        for (key, item) in object {
            result[key] = legacyValue(item)
        }
        return .object(result)
    }
}

func schemaValue(_ json: String) -> Value {
    guard let data = json.data(using: .utf8),
          let parsed = try? MCPJSONValue(jsonData: data) else {
        return .object(["type": .string("object")])
    }
    return legacyValue(parsed)
}

func errorResult(_ message: String) -> CallTool.Result {
    .init(
        content: [.text(text: message, annotations: nil, _meta: nil)],
        isError: true
    )
}

func callTool(name: String, arguments: [String: Value]?) async -> CallTool.Result {
    guard let definition = AvedoMCPTools.definition(named: name) else {
        return errorResult("Unknown tool: \(name)")
    }
    do {
        let argumentsValue: MCPJSONValue
        if let arguments {
            let argumentsData = try JSONEncoder().encode(arguments)
            argumentsValue = try MCPJSONValue(jsonData: argumentsData)
        } else {
            argumentsValue = .object([:])
        }
        let result = try await Task.detached(priority: .userInitiated) {
            try client.call(tool: definition.name, arguments: argumentsValue)
        }.value
        let resultData = try MCPWireCoding.jsonData(result)
        let text = String(decoding: resultData, as: UTF8.self)
        let structured: Value = legacyValue(result)
        return CallTool.Result(
            content: [.text(text: text, annotations: nil, _meta: nil)],
            structuredContent: Optional(structured),
            isError: false
        )
    } catch let error as MCPClientError {
        return errorResult(error.errorDescription ?? "Avedo MCP error")
    } catch {
        return errorResult("Avedo MCP error: \(error.localizedDescription)")
    }
}

let server = Server(
    name: AvedoMCPTools.serverName,
    version: AvedoMCPTools.serverVersion,
    capabilities: .init(tools: .init(listChanged: false))
)

await server.withMethodHandler(ListTools.self) { _ in
    let tools = AvedoMCPTools.catalog.map { definition in
        Tool(
            name: definition.name,
            description: definition.description,
            inputSchema: schemaValue(definition.inputSchemaJSON),
            annotations: .init(
                readOnlyHint: definition.readOnly,
                destructiveHint: false,
                idempotentHint: definition.readOnly,
                openWorldHint: false
            )
        )
    }
    return .init(tools: tools)
}

await server.withMethodHandler(CallTool.self) { params in
    await callTool(name: params.name, arguments: params.arguments)
}

do {
    let transport = StdioTransport()
    try await server.start(transport: transport)
    // 0.12.1 не имеет waitUntilFinished(): ждём receive-loop сервера.
    await server.waitUntilCompleted()
    exit(0)
} catch {
    FileHandle.standardError.write(Data("avedo-mcp-legacy: \(error)\n".utf8))
    exit(1)
}
