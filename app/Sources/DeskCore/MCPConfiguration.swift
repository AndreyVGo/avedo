import Foundation

/// Готовый JSON-конфиг MCP-клиента и путь к helper в бандле Avedo.
public enum MCPConfiguration {
    public static let helperName = "avedo-mcp"
    public static let helperRelativePath = "Contents/Helpers/avedo-mcp"
    public static let legacyHelperRelativePath = "Contents/Helpers/avedo-mcp-legacy"

    public static func helperPath(bundleURL: URL) -> String {
        bundleURL.appendingPathComponent(helperRelativePath).path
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
}
