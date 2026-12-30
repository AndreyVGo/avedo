import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct OpeningCommandsTests {
    @Test func openingKeepsSavedCommandsAndDoesNotRunThem() throws {
        let probe = try AgentProbe()
        defer { probe.remove() }
        var snapshot = AvedoSnapshot.empty
        snapshot.settings.commands = [probe.command()]
        let model = AvedoModel.opening(store: TestAvedoStore(snapshot))
        #expect(model.commands.map(\.id) == [probe.commandID])
        #expect(probe.markerText() == nil)
    }

    @Test func openingWithEmptyCommandListDoesNotAddAnything() {
        let model = AvedoModel.opening(store: TestAvedoStore(.empty))
        #expect(model.commands.isEmpty)
    }
}
