import Foundation
import Testing
@testable import AvedoCore
@testable import AvedoData

@MainActor
struct MCPPersistTests {
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-mcp-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func mcpToggleRoundTripsThroughSettingsFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(!model.mcpEnabled)

        model.mcpEnabled = true
        let enabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(enabled.contains("\"mcpEnabled\" : true"))
        let reopened = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(reopened.mcpEnabled)
        #expect(reopened.mcpStatus == .off)

        reopened.mcpEnabled = false
        let disabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(!disabled.contains("mcpEnabled"))
        #expect(!AvedoModel.opening(store: FileAvedoStore(directory: folder)).mcpEnabled)
    }

    @Test func mcpAllowTaskWritesRoundTripsThroughSettingsFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(!model.mcpAllowTaskWrites)

        model.mcpEnabled = true
        model.mcpAllowTaskWrites = true
        let enabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(enabled.contains("\"mcpEnabled\" : true"))
        #expect(enabled.contains("\"mcpAllowTaskWrites\" : true"))
        let reopened = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(reopened.mcpEnabled)
        #expect(reopened.mcpAllowTaskWrites)

        reopened.mcpAllowTaskWrites = false
        let disabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(!disabled.contains("mcpAllowTaskWrites"))
        #expect(!AvedoModel.opening(store: FileAvedoStore(directory: folder)).mcpAllowTaskWrites)
    }
}
