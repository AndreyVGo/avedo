import Foundation
import Testing
@testable import DeskCore

struct TestStoreFailure: Error, CustomStringConvertible {
    var description: String { "сломанный файл" }
}

final class TestDeskStore: DeskStoring {
    var snapshot: DeskSnapshot
    private(set) var saves = 0
    private(set) var settingsSaves = 0
    private(set) var analyticsSaves = 0
    var analyticsFile: AnalyticsFile = .empty
    private let failing: Bool
    var agentWorkingDirectory: String? = nil

    var fullSaves: Int { saves - settingsSaves }

    init(_ snapshot: DeskSnapshot = .sample(), failing: Bool = false) {
        self.snapshot = snapshot
        self.failing = failing
    }

    func load() throws -> DeskSnapshot {
        if failing { throw TestStoreFailure() }
        return snapshot
    }

    func save(_ snapshot: DeskSnapshot) throws {
        if failing { throw TestStoreFailure() }
        saves += 1
        self.snapshot = snapshot
    }

    func saveSettings(_ settings: DeskSettings) throws {
        if failing { throw TestStoreFailure() }
        saves += 1
        settingsSaves += 1
        snapshot.settings = settings
    }

    func loadAnalytics() -> AnalyticsFile {
        analyticsFile
    }

    func saveAnalytics(_ file: AnalyticsFile) throws {
        if failing { throw TestStoreFailure() }
        analyticsSaves += 1
        analyticsFile = file
    }
}

@MainActor
struct AgentProbe {
    let root: URL
    let script: URL
    let commandID = "probe"

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-agent-probe-\(UUID().uuidString)", isDirectory: true)
        script = root.appendingPathComponent("probe")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let source = """
        #!/bin/zsh
        print -n x >> "${0:A}.marker"
        print -l -- "$@" > "${0:A}.args"
        while IFS= read -r line; do
          print -r -- "$line" >> "${0:A}.inbox"
        done
        """
        try Data(source.utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    static func snapshot() -> DeskSnapshot {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-203", title: "Карточка для пробы", column: .back, quadrant: 1, who: "Иван"),
        ]
        snapshot.tree = [
            TreeNode(id: "desk", kind: .project, name: "Проект", children: [
                TreeNode(id: "N-1", kind: .task, name: "Задача"),
            ]),
        ]
        snapshot.settings.place = Place(section: .today, taskLayout: .board, cardID: "T-203")
        return snapshot
    }

    func command(arguments: [String] = []) -> AgentCommand {
        AgentCommand(id: commandID, title: "probe", executable: script.path, arguments: arguments)
    }

    func model(arguments: [String]) -> DeskModel {
        var snapshot = Self.snapshot()
        snapshot.settings.commands = [command(arguments: arguments)]
        return DeskModel(snapshot: snapshot, store: nil)
    }

    func markerText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".marker"), encoding: .utf8)
    }

    func argsText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".args"), encoding: .utf8)
    }

    func inboxText() -> String? {
        try? String(contentsOf: URL(fileURLWithPath: script.path + ".inbox"), encoding: .utf8)
    }

    func waitMarker() async throws -> String {
        let found = await waitUntil { markerText() != nil }
        #expect(found)
        return markerText() ?? ""
    }

    func waitArgs() async throws -> String {
        let found = await waitUntil { argsText() != nil }
        #expect(found)
        return argsText() ?? ""
    }

    func waitInbox(containing needle: String? = nil) async throws -> String {
        let found = await waitUntil {
            guard let text = inboxText(), !text.isEmpty else { return false }
            guard let needle else { return true }
            return text.contains(needle)
        }
        #expect(found)
        return inboxText() ?? ""
    }

    func waitUntil(_ body: () -> Bool) async -> Bool {
        await Self.waitUntil(body)
    }

    static func waitUntil(_ body: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if body() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return body()
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
