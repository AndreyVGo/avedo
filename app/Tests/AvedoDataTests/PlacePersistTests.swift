import AvedoCore
@testable import AvedoData
import Foundation
import Testing

@MainActor
struct PlacePersistTests {
    @Test func navigationRewritesOnlySettingsJson() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let store = FileAvedoStore(directory: folder)
        let model = AvedoModel.opening(store: store)

        let before = try files(folder)
        let untouchedBefore = before.filter { $0.key != "settings.json" }
        let settingsBefore = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)

        model.show(section: .setup)
        model.show(layout: .tree)
        model.toggleExpanded("tree-PRJ-80")
        model.open("PRJ-109")
        model.showClosed = true
        model.showManage = false

        let after = try files(folder)
        let untouchedAfter = after.filter { $0.key != "settings.json" }
        #expect(untouchedAfter.mapValues(\.inode) == untouchedBefore.mapValues(\.inode))
        #expect(untouchedAfter.mapValues(\.data) == untouchedBefore.mapValues(\.data))
        #expect(untouchedAfter.keys.sorted() == untouchedBefore.keys.sorted())
        for name in [
            "tasks/T-203.md", "decisions/PRJ-109.md", "people.json", "companies.json",
            "contracts.json", "tree.json",
        ] {
            #expect(untouchedBefore.keys.contains(name))
        }

        let settingsAfter = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(settingsAfter != settingsBefore)
        #expect(settingsAfter.contains("\"section\" : \"tasks\""))
        #expect(settingsAfter.contains("\"taskLayout\" : \"tree\""))
        #expect(settingsAfter.contains("\"cardID\" : \"PRJ-109\""))
        #expect(settingsAfter.contains("\"showClosed\" : true"))
        #expect(settingsAfter.contains("\"showManage\" : false"))

        let again = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(again.place == model.place)
        #expect(again.place.section == .tasks)
        #expect(again.place.taskLayout == .tree)
        #expect(again.place.cardID == "PRJ-109")
        #expect(again.expanded == model.expanded)
        #expect(!again.expanded.contains("tree-PRJ-80"))
        #expect(again.showClosed)
        #expect(again.showManage == false)
    }

    @Test func spotlightToggleRoundTripsThroughSettingsFile() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(!model.spotlightEnabled)

        model.spotlightEnabled = true
        let enabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(enabled.contains("\"spotlightEnabled\" : true"))
        let reopened = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        #expect(reopened.spotlightEnabled)

        reopened.spotlightEnabled = false
        let disabled = try String(
            contentsOf: folder.appendingPathComponent("settings.json"),
            encoding: .utf8
        )
        #expect(!disabled.contains("spotlightEnabled"))
        #expect(!AvedoModel.opening(store: FileAvedoStore(directory: folder)).spotlightEnabled)
    }

    @Test func loadReadsEveryFileOnceAndResaveTouchesNothing() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let fileCount = try files(folder).count
        let store = FileAvedoStore(directory: folder)
        let loaded = try store.load()
        #expect(store.fileReads == fileCount)
        let before = try files(folder).mapValues(\.inode)
        try store.save(loaded)
        #expect(try files(folder).mapValues(\.inode) == before)
    }

    @Test func cardChangeRewritesOnlyThatTask() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileAvedoStore(directory: folder).save(.sample())
        let model = AvedoModel.opening(store: FileAvedoStore(directory: folder))
        let before = try files(folder).mapValues(\.inode)

        model.move("T-203", to: .work)

        let after = try files(folder).mapValues(\.inode)
        #expect(after["tasks/T-203.md"] != before["tasks/T-203.md"])
        #expect(after["tasks/T-158.md"] == before["tasks/T-158.md"])
        #expect(after["decisions/PRJ-109.md"] == before["decisions/PRJ-109.md"])
        #expect(after["tree.json"] == before["tree.json"])
        #expect(after["people.json"] == before["people.json"])
        #expect(after["companies.json"] == before["companies.json"])
        #expect(after["contracts.json"] == before["contracts.json"])

        let reloaded = try FileAvedoStore(directory: folder).load()
        #expect(reloaded.cards.first { $0.id == "T-203" }?.column == .work)
        #expect(reloaded.settings.place.cardID == "T-203")
    }

    private func files(_ folder: URL) throws -> [String: (inode: NSNumber, data: Data)] {
        var result: [String: (inode: NSNumber, data: Data)] = [:]
        let base = folder.resolvingSymlinksInPath().path
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys
        ) else { return result }
        for case let url as URL in enumerator {
            let values = try url.resourceValues(forKeys: Set(keys))
            guard values.isRegularFile == true else { continue }
            let path = url.resolvingSymlinksInPath().path
            let relative = path.hasPrefix(base + "/") ? String(path.dropFirst(base.count + 1)) : url.lastPathComponent
            result[relative] = (try fileNumber(url), try Data(contentsOf: url))
        }
        return result
    }
}
