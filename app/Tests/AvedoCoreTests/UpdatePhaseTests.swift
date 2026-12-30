import Foundation
import Testing
@testable import AvedoCore

struct UpdatePhaseTests {
    @Test func availablePhaseOffersAction() {
        let phase = UpdatePhase.available(version: "0.4.0")
        #expect(phase.isUpdateAvailable)
        #expect(!phase.isBusy)
        #expect(phase.isActive)
        #expect(phase.canCancel)
        #expect(phase.version == "0.4.0")
    }

    @Test func readyPhaseOffersInstall() {
        let phase = UpdatePhase.ready(version: "0.4.0")
        #expect(phase.isUpdateAvailable)
        #expect(phase.canCancel)
        #expect(phase.version == "0.4.0")
    }

    @Test func busyPhasesShowProgress() {
        let downloading = UpdatePhase.downloading(version: "0.4.0", received: 50, expected: 200)
        #expect(downloading.isBusy)
        #expect(downloading.isActive)
        #expect(downloading.canCancel)
        #expect(downloading.downloadProgress == 0.25)

        #expect(UpdatePhase.checking.isBusy)
        #expect(UpdatePhase.checking.canCancel)
        let preparing = UpdatePhase.preparing(version: "0.4.0", progress: 0.5)
        #expect(preparing.isBusy)
        #expect(!preparing.canCancel)
        #expect(UpdatePhase.installing(version: "0.4.0").isBusy)
        #expect(!UpdatePhase.installing(version: "0.4.0").canCancel)
    }

    @Test func unknownSizeGivesNoProgress() {
        #expect(UpdatePhase.downloading(version: "0.4.0", received: 10, expected: nil).downloadProgress == nil)
        #expect(UpdatePhase.downloading(version: "0.4.0", received: 10, expected: 0).downloadProgress == nil)
    }

    @Test func installOnQuitIsCalmAndHasNoAction() {
        let phase = UpdatePhase.installOnQuit(version: "0.5.0")
        #expect(phase.isReadyOnQuit)
        #expect(phase.version == "0.5.0")
        #expect(!phase.isActive)
        #expect(!phase.isUpdateAvailable)
        #expect(!phase.isBusy)
        #expect(!phase.canCancel)
        #expect(phase.downloadProgress == nil)
    }

    @Test func finishedPhasesAreQuiet() {
        for phase in [UpdatePhase.idle, .upToDate, .failed(message: "offline")] {
            #expect(!phase.isActive)
            #expect(!phase.isUpdateAvailable)
            #expect(!phase.isBusy)
            #expect(!phase.canCancel)
        }
    }
}
