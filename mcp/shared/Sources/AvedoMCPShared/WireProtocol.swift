import Foundation

/// Версионированный JSON-lines протокол между helper и локальным API Avedo.
/// Не является MCP SDK: helper переводит MCP `tools/call` в одну строку
/// запроса и одну строку ответа поверх Unix domain socket.
public enum MCPWireProtocol {
    public static let version = 1
    public static let socketFileName = "mcp.sock"
    public static let authFileName = "mcp.auth"
    public static let maxLineBytes = 1 << 20
    public static let defaultTimeout: TimeInterval = 10
    public static let methodPing = "ping"
    public static let methodCall = "call"
}

/// Простое JSON-значение для аргументов и результатов инструментов.
/// Нужно, чтобы контракт был `Sendable` и не зависел от `Foundation`-типов
/// вроде `Any`/`NSDictionary`.
public enum MCPJSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case array([MCPJSONValue])
    case object([String: MCPJSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([MCPJSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: MCPJSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Неподдерживаемое JSON-значение."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// Разбирает JSON-данные (объект, массив, скаляр) в значение контракта.
    public init(jsonData: Data) throws {
        self = try JSONDecoder().decode(MCPJSONValue.self, from: jsonData)
    }
}

public struct MCPWireRequest: Codable, Sendable, Equatable {
    public var version: Int
    public var id: String
    public var method: String
    public var auth: String
    public var tool: String?
    public var arguments: MCPJSONValue

    public init(
        version: Int = MCPWireProtocol.version,
        id: String,
        method: String,
        auth: String,
        tool: String? = nil,
        arguments: MCPJSONValue = .object([:])
    ) {
        self.version = version
        self.id = id
        self.method = method
        self.auth = auth
        self.tool = tool
        self.arguments = arguments
    }

    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case id
        case method
        case auth
        case tool
        case arguments
    }
}

public struct MCPWireErrorPayload: Codable, Sendable, Equatable {
    public var code: String
    public var message: String

    public init(code: String, message: String) {
        self.code = code
        self.message = message
    }
}

public struct MCPWireResponse: Codable, Sendable, Equatable {
    /// Используется как `v` в JSON-строке; поле названо `version` в Swift.
    public var version: Int
    public var id: String
    public var ok: Bool
    public var result: MCPJSONValue?
    public var error: MCPWireErrorPayload?

    public init(
        version: Int = MCPWireProtocol.version,
        id: String,
        ok: Bool,
        result: MCPJSONValue? = nil,
        error: MCPWireErrorPayload? = nil
    ) {
        self.version = version
        self.id = id
        self.ok = ok
        self.result = result
        self.error = error
    }

    private enum CodingKeys: String, CodingKey {
        case version = "v"
        case id
        case ok
        case result
        case error
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(Int.self, forKey: .version)
        id = try container.decode(String.self, forKey: .id)
        ok = try container.decode(Bool.self, forKey: .ok)
        result = try container.decodeIfPresent(MCPJSONValue.self, forKey: .result)
        error = try container.decodeIfPresent(MCPWireErrorPayload.self, forKey: .error)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(id, forKey: .id)
        try container.encode(ok, forKey: .ok)
        try container.encodeIfPresent(result, forKey: .result)
        try container.encodeIfPresent(error, forKey: .error)
    }
}

public enum MCPWireCoding {
    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func jsonData<T: Encodable>(_ value: T) throws -> Data {
        try encoder().encode(value)
    }

    public static func line<T: Encodable>(_ value: T) throws -> Data {
        var data = try encoder().encode(value)
        data.append(0x0A)
        return data
    }

    public static func decodeLine<T: Decodable>(_ data: Data, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: data)
    }
}
