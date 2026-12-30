import CoreFoundation
import Foundation

/// Состояние локального MCP-сервера Avedo для настроек.
public enum MCPServerStatus: Equatable, Sendable {
    case off
    case running
    case error(String)

    public var isRunning: Bool {
        if case .running = self { return true }
        return false
    }

    public var title: String {
        switch self {
        case .off:
            deskLocalized("Не запущен")
        case .running:
            deskLocalized("Запущен · ожидает подключения")
        case .error(let message):
            String(format: deskLocalized("Ошибка: %@"), message)
        }
    }
}

/// Запрос локального API Avedo после разбора JSON-строки.
public struct MCPAPIRequest: @unchecked Sendable {
    public var version: Int
    public var id: String
    public var method: String
    public var tool: String?
    public var arguments: [String: Any]

    public init(
        version: Int,
        id: String,
        method: String,
        tool: String?,
        arguments: [String: Any]
    ) {
        self.version = version
        self.id = id
        self.method = method
        self.tool = tool
        self.arguments = arguments
    }
}

/// Результат обработки запроса на главном акторе.
public struct MCPAPIOutcome: @unchecked Sendable {
    public var result: Any?
    public var errorCode: String?
    public var errorMessage: String?

    public static func ok(_ value: Any) -> MCPAPIOutcome {
        MCPAPIOutcome(result: value, errorCode: nil, errorMessage: nil)
    }

    public static func failure(_ code: String, _ message: String) -> MCPAPIOutcome {
        MCPAPIOutcome(result: nil, errorCode: code, errorMessage: message)
    }

    public var isSuccess: Bool { errorCode == nil }
}

enum MCPWireConstants {
    static let version = 1
    static let socketFileName = "mcp.sock"
    static let authFileName = "mcp.auth"
    static let methodPing = "ping"
    static let methodCall = "call"
    static let maxRequestBytes = 1 << 20
    static let maxResponseBytes = 4 << 20
    static let clientTimeoutSeconds = 5
}

enum MCPWireErrorCode {
    static let unauthorized = "unauthorized"
    static let invalidRequest = "invalid_request"
    static let versionUnsupported = "version_unsupported"
    static let unknownTool = "unknown_tool"
    static let invalidArguments = "invalid_arguments"
    static let notFound = "not_found"
    static let unavailable = "unavailable"
    static let writeDisabled = "write_disabled"
    static let internalError = "internal_error"
}

enum MCPWireJSON {
    static func encode(_ object: [String: Any]) -> Data? {
        JSONSerialization.isValidJSONObject(object)
            ? try? JSONSerialization.data(
                withJSONObject: object,
                options: [.sortedKeys, .withoutEscapingSlashes]
            )
            : nil
    }

    static func success(id: String, value: Any?) -> Data? {
        encode([
            "v": MCPWireConstants.version,
            "id": id,
            "ok": true,
            "result": value ?? NSNull(),
        ])
    }

    static func failure(id: String, code: String, message: String) -> Data? {
        encode([
            "v": MCPWireConstants.version,
            "id": id,
            "ok": false,
            "error": ["code": code, "message": message],
        ])
    }
}

/// Разбор чисел и строк из словаря `JSONSerialization` без путаницы Bool/Int.
struct MCPArgumentReader {
    let raw: [String: Any]

    init(_ raw: [String: Any]) {
        self.raw = raw
    }

    func has(_ key: String) -> Bool {
        raw[key] != nil && !(raw[key] is NSNull)
    }

    func isPresent(_ key: String) -> Bool {
        raw.keys.contains(key)
    }

    func isNull(_ key: String) -> Bool {
        raw[key] is NSNull
    }

    /// Отклоняет аргументы, которых нет в схеме инструмента.
    func rejectUnknownKeys(_ allowed: Set<String>) throws {
        for key in raw.keys.sorted() where !allowed.contains(key) {
            throw MCPArgumentError(String(format: deskLocalized("Неизвестный аргумент: %@"), key))
        }
    }

    func string(_ key: String) throws -> String? {
        guard has(key) else { return nil }
        guard let value = raw[key] as? String else {
            throw MCPArgumentError(String(format: deskLocalized("Поле «%@» должно быть строкой."), key))
        }
        return value
    }

    func requiredString(_ key: String) throws -> String {
        guard let value = try string(key)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            throw MCPArgumentError(String(format: deskLocalized("Поле «%@» обязательно."), key))
        }
        return value
    }

    func int(_ key: String) throws -> Int? {
        guard has(key) else { return nil }
        guard let value = Self.integer(raw[key]) else {
            throw MCPArgumentError(String(format: deskLocalized("Поле «%@» должно быть целым числом."), key))
        }
        return value
    }

    func bool(_ key: String) throws -> Bool? {
        guard has(key) else { return nil }
        guard let value = raw[key] as? Bool else {
            throw MCPArgumentError(String(format: deskLocalized("Поле «%@» должно быть true или false."), key))
        }
        return value
    }

    func stringArray(_ key: String) throws -> [String]? {
        guard has(key) else { return nil }
        guard let array = raw[key] as? [Any] else {
            throw MCPArgumentError(String(format: deskLocalized("Поле «%@» должно быть массивом строк."), key))
        }
        var result: [String] = []
        for item in array {
            guard let text = item as? String else {
                throw MCPArgumentError(String(format: deskLocalized("Поле «%@» должно быть массивом строк."), key))
            }
            result.append(text)
        }
        return result
    }

    static func integer(_ value: Any?) -> Int? {
        guard let value else { return nil }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() { return nil }
            let double = number.doubleValue
            guard double == double.rounded(),
                  double >= Double(Int.min),
                  double <= Double(Int.max) else { return nil }
            return number.intValue
        }
        if value is Bool { return nil }
        if let int = value as? Int { return int }
        return nil
    }
}

struct MCPArgumentError: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}
