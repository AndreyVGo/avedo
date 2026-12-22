import Foundation
import Testing
@testable import DeskCore

@MainActor
struct AgentRunTests {
    @Test func sessionArgumentsDropOneShotFlags() {
        let tool = AgentCommand(
            id: "alpha",
            title: "alpha",
            executable: "/tmp/alpha",
            arguments: ["--keep", "--ask", "--once"],
            oneShotFlags: ["--ask", "--once"]
        )
        #expect(AgentLaunch.sessionArguments(for: tool) == ["--keep"])
        #expect(tool.arguments == ["--keep", "--ask", "--once"])

        let plain = AgentCommand(
            id: "beta",
            title: "beta",
            executable: "/usr/local/bin/beta",
            arguments: ["--ask", "--once"]
        )
        #expect(AgentLaunch.sessionArguments(for: plain) == ["--ask", "--once"])

        let all = AgentCommand(
            id: "gamma",
            title: "gamma",
            executable: "/tmp/gamma",
            arguments: ["--x"],
            oneShotFlags: ["--x"]
        )
        #expect(AgentLaunch.sessionArguments(for: all) == [])
    }

    @Test func openingDoesNotSpawnAndTheSessionReceivesThePackage() async throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        var snapshot = AgentProbe.snapshot()
        snapshot.settings.commands = [
            AgentCommand(
                id: probe.commandID,
                title: "probe",
                executable: probe.script.path,
                arguments: ["--no-memory", "-p", "--prompt"],
                oneShotFlags: ["-p", "--prompt"]
            ),
        ]
        let store = TestDeskStore(snapshot)
        let model = DeskModel.opening(store: store)
        defer { model.stopAgent() }
        #expect(probe.markerText() == nil)
        #expect(model.agentSession == nil)
        #expect(model.agentRunning == false)
        let cards = model.cards
        let answers = model.answers

        model.show(section: .tasks)
        let savesAfterShow = store.saves
        let saved = store.snapshot
        model.askAgent()
        #expect(probe.markerText() == nil)
        #expect(model.agentChoice == true)
        #expect(model.agentSession == nil)

        model.beginAgent(probe.commandID)
        let inbox = try await probe.waitInbox()
        let package = try #require(model.placePackage())
        let firstLine = inbox.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? ""
        #expect(jsonEqual(firstLine, package.json))
        #expect(package.place == "task")
        #expect(package.id == "T-203")
        #expect(package.status == "ждут вас")
        #expect(model.agentSession?.isRunning == true)
        #expect(model.agentRunning == true)
        #expect(model.agentNote == nil)
        #expect(probe.markerText() == "x")
        let args = try await probe.waitArgs()
        #expect(!args.contains("-p"))
        #expect(!args.contains("--prompt"))
        #expect(args.contains("--no-memory"))
        #expect(model.commands.first?.arguments == ["--no-memory", "-p", "--prompt"])
        model.sendToAgent("следующая\n")
        _ = try await probe.waitInbox(containing: "следующая")
        #expect(model.agentSession?.isRunning == true)
        #expect(model.cards == cards)
        #expect(model.answers == answers)
        #expect(store.saves == savesAfterShow)
        #expect(store.snapshot == saved)
        #expect(model.costLine.value == Money.notCalculated)
    }

    @Test func secondPressDoesNotSpawnAgain() async throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        let model = probe.model(arguments: [])
        defer { model.stopAgent() }
        model.show(section: .tasks)
        model.askAgent()
        model.beginAgent(probe.commandID)
        #expect(try await probe.waitMarker() == "x")
        #expect(model.agentSession?.isRunning == true)
        model.askAgent()
        model.beginAgent(probe.commandID)
        try await Task.sleep(for: .milliseconds(200))
        #expect(probe.markerText() == "x")
        #expect(model.agentSession?.isRunning == true)
        let inbox = try await probe.waitInbox()
        #expect(jsonEqual(inbox.split(separator: "\n").first.map(String.init) ?? "", model.placePackage()?.json ?? ""))
    }

    @Test func missingExecutableShowsTextAndDoesNotInventNumbers() async throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        var snapshot = AgentProbe.snapshot()
        snapshot.settings.commands = [
            AgentCommand(
                id: "gone",
                title: "gone",
                executable: probe.root.appendingPathComponent("missing-bin").path,
                arguments: []
            ),
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        defer { model.stopAgent() }
        model.show(section: .analytics)
        model.askAgent()
        model.beginAgent("gone")
        #expect(model.agentSession == nil)
        #expect(model.agentNote?.contains(AgentCopy.launchFailed) == true)
        #expect(probe.markerText() == nil)
        #expect(model.hoursLine.value == Money.notCalculated)
        #expect(model.costLine.value == Money.notCalculated)
        #expect(model.marginLine.value == Money.notCalculated)
    }

    @Test func unselectedPlaceOrCommandDoesNotSpawn() async throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        let model = probe.model(arguments: [])
        defer { model.stopAgent() }
        model.place = Place(section: .tasks, taskLayout: .board, cardID: nil)
        model.askAgent()
        #expect(probe.markerText() == nil)
        #expect(model.agentNote == AgentCopy.placeMissing)
        #expect(model.agentChoice == false)
        #expect(model.agentSession == nil)

        model.place = Place(section: .tasks, taskLayout: .tree, cardID: "desk")
        model.askAgent()
        #expect(model.selection == .node("desk"))
        #expect(probe.markerText() == nil)
        #expect(model.agentNote == AgentCopy.placeMissing)

        model.show(section: .analytics)
        model.commands = []
        model.askAgent()
        #expect(probe.markerText() == nil)
        #expect(model.agentNote == AgentCopy.commandMissing)
        #expect(model.agentChoice == false)
        #expect(model.costLine.value == Money.notCalculated)

        model.commands = [probe.command()]
        model.askAgent()
        #expect(model.agentChoice == true)
        #expect(probe.markerText() == nil)
        model.setAgentChoice(false)
        #expect(probe.markerText() == nil)
        #expect(model.agentNote == AgentCopy.commandMissing)
        #expect(model.agentSession == nil)
    }

    @Test func flagEditStaysOnTheRowAndDoesNotAssignTheButton() async throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        var snapshot = AgentProbe.snapshot()
        snapshot.settings.commands = [
            AgentCommand(id: "alpha", title: "alpha", executable: probe.script.path, arguments: ["-p"]),
            AgentCommand(id: "beta", title: "beta", executable: probe.root.appendingPathComponent("beta").path, arguments: ["exec"]),
        ]
        snapshot.settings.place.cardID = "T-203"
        let store = TestDeskStore(snapshot)
        let model = DeskModel.opening(store: store)
        defer { model.stopAgent() }
        model.editingCommandID = "alpha"
        model.setCommandArguments("--no-memory\n--verbatim\n")
        #expect(model.commands.first { $0.id == "alpha" }?.arguments == ["--no-memory", "--verbatim"])
        #expect(model.commands.first { $0.id == "beta" }?.arguments == ["exec"])
        #expect(store.snapshot.settings.place.cardID == "T-203")
        #expect(store.snapshot.settings.commands.map(\.id) == ["alpha", "beta"])

        let again = DeskModel.opening(store: store)
        defer { again.stopAgent() }
        #expect(again.commands.first { $0.id == "alpha" }?.arguments == ["--no-memory", "--verbatim"])
        #expect(again.commands.first { $0.id == "beta" }?.arguments == ["exec"])
        #expect(again.agentSession == nil)
        again.show(section: .tasks)
        again.askAgent()
        #expect(again.agentChoice == true)
        #expect(probe.markerText() == nil)
        #expect(again.agentSession == nil)
    }
}

private func jsonEqual(_ left: String, _ right: String) -> Bool {
    guard let lhs = try? JSONSerialization.jsonObject(with: Data(left.utf8)),
          let rhs = try? JSONSerialization.jsonObject(with: Data(right.utf8))
    else { return false }
    return canonicalJSON(lhs) == canonicalJSON(rhs)
}

private func canonicalJSON(_ value: Any) -> String {
    switch value {
    case let text as String:
        return text.precomposedStringWithCanonicalMapping
    case let list as [Any]:
        return "[\(list.map(canonicalJSON).joined(separator: ","))]"
    case let object as [String: Any]:
        return "{\(object.keys.sorted().map { "\($0)=\(canonicalJSON(object[$0] as Any))" }.joined(separator: ","))}"
    default:
        return String(describing: value)
    }
}
