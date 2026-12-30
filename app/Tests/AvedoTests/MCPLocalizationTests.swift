import Foundation
import Testing
@testable import Avedo

struct MCPLocalizationTests {
    private func strings(_ language: String) throws -> [String: String] {
        let app = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let url = app
            .appendingPathComponent("Support/Localization/\(language).lproj/Localizable.strings")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: nil
        )
        return try #require(plist as? [String: String])
    }

    @Test func mcpHelperLabelsAreLocalizedInRussianAndEnglish() throws {
        let keys = [
            "MCP",
            "MCP-сервер",
            "Скопировать конфигурацию",
            "Современный · macOS 15+",
            "Совместимый · macOS 13+",
            "Требуется macOS 15",
            "Разрешить изменение задач",
            "Изменение задач разрешено",
            "Только чтение",
        ]
        let ru = try strings("ru")
        let en = try strings("en")
        for key in keys {
            #expect(ru[key]?.isEmpty == false, "ru: \(key)")
            #expect(en[key]?.isEmpty == false, "en: \(key)")
        }
        #expect(ru["Современный · macOS 15+"] == "Современный · macOS 15+")
        #expect(ru["Совместимый · macOS 13+"] == "Совместимый · macOS 13+")
        #expect(en["Современный · macOS 15+"] == "Modern · macOS 15+")
        #expect(en["Совместимый · macOS 13+"] == "Compatible · macOS 13+")
        #expect(en["Требуется macOS 15"] == "Requires macOS 15")
        #expect(en["Скопировать конфигурацию"] == "Copy configuration")
        #expect(ru["Разрешить изменение задач"] == "Разрешить изменение задач")
        #expect(en["Разрешить изменение задач"] == "Allow task changes")
        #expect(en["Изменение задач разрешено"] == "Task changes allowed")
        #expect(en["Только чтение"] == "Read only")
    }
}
