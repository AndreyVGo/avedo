import Foundation

/// Готовый JSON-конфиг MCP-клиента и путь к helper в бандле Avedo.
/// В бандле лежат два helper: современный (macOS 15+) и совместимый (macOS 13+).
public enum MCPConfiguration {
    public static let helperName = "avedo-mcp"
    public static let legacyHelperName = "avedo-mcp-legacy"
    public static let helperRelativePath = "Contents/Helpers/avedo-mcp"
    public static let legacyHelperRelativePath = "Contents/Helpers/avedo-mcp-legacy"

    /// Вариант helper, который пользователь выбирает для своего MCP-клиента.
    /// Автоматический выбор не делается: оба варианта показываются в настройках.
    public enum Helper: String, CaseIterable, Sendable {
        case modern
        case legacy

        public var helperName: String {
            switch self {
            case .modern: MCPConfiguration.helperName
            case .legacy: MCPConfiguration.legacyHelperName
            }
        }

        public var relativePath: String {
            switch self {
            case .modern: MCPConfiguration.helperRelativePath
            case .legacy: MCPConfiguration.legacyHelperRelativePath
            }
        }

        public var minimumMacOSMajor: Int {
            switch self {
            case .modern: 15
            case .legacy: 13
            }
        }

        /// Метка варианта в настройках (ключ локализации).
        public var titleKey: String {
            switch self {
            case .modern: "Современный · macOS 15+"
            case .legacy: "Совместимый · macOS 13+"
            }
        }

        /// Короткий статус недоступности (ключ локализации), если ОС не подходит.
        public var unavailableKey: String? {
            switch self {
            case .modern: "Требуется macOS 15"
            case .legacy: nil
            }
        }

        public var accessibilityIdentifier: String {
            "mcp-variant-\(rawValue)"
        }

        public var copyAccessibilityIdentifier: String {
            switch self {
            case .modern: "mcp-copy-config"
            case .legacy: "mcp-copy-legacy-config"
            }
        }

        public var availabilityAccessibilityIdentifier: String {
            "mcp-variant-\(rawValue)-requirement"
        }

        public func isAvailable(onMacOSMajor major: Int) -> Bool {
            major >= minimumMacOSMajor
        }
    }

    public static func helperPath(bundleURL: URL, variant: Helper = .modern) -> String {
        bundleURL.appendingPathComponent(variant.relativePath).path
    }

    public static func legacyHelperPath(bundleURL: URL) -> String {
        helperPath(bundleURL: bundleURL, variant: .legacy)
    }

    public static func clientJSON(helperPath: String) -> String {
        let object: [String: Any] = [
            "mcpServers": [
                "avedo": [
                    "command": helperPath,
                    "args": [],
                ],
            ],
        ]
        guard let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        ) else {
            return ""
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Конфигурация для выбранного пользователем helper в текущем бандле.
    public static func clientJSON(bundleURL: URL, variant: Helper) -> String {
        clientJSON(helperPath: helperPath(bundleURL: bundleURL, variant: variant))
    }
}
