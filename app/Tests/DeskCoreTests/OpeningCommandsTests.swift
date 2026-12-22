import Foundation
import Testing
@testable import DeskCore

@MainActor
struct OpeningCommandsTests {
    @Test func openingKeepsSavedCommandsAndDoesNotRunThem() throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        var snapshot = DeskSnapshot.empty
        snapshot.settings.commands = [probe.command()]
        let model = DeskModel.opening(store: TestDeskStore(snapshot))
        #expect(model.commands.map(\.id) == [probe.commandID])
        #expect(probe.markerText() == nil)
    }

    @Test func openingWithEmptyCommandListDoesNotAddAnything() {
        let model = DeskModel.opening(store: TestDeskStore(.empty))
        #expect(model.commands.isEmpty)
    }
}
