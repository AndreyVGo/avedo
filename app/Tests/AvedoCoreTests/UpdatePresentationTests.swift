import Foundation
import Testing
@testable import AvedoCore

/// Режим обновления решает, что видно в окне: в автообновлении нет кнопок
/// и обновление ставится при выходе, в ручном — кнопки загрузки и установки.
struct UpdatePresentationTests {
    @Test func headerIsShownOnlyInManualMode() {
        for phase in [
            UpdatePhase.available(version: "0.4.0"),
            .ready(version: "0.4.0"),
            .checking,
            .downloading(version: "0.4.0", received: 1, expected: 2),
            .installing(version: "0.4.0"),
        ] {
            #expect(UpdatePresentation.showsHeaderControl(automaticUpdates: false, phase: phase))
            #expect(!UpdatePresentation.showsHeaderControl(automaticUpdates: true, phase: phase))
        }
        for phase in [
            UpdatePhase.idle,
            .installOnQuit(version: "0.4.0"),
            .upToDate,
            .failed(message: "offline"),
        ] {
            #expect(!UpdatePresentation.showsHeaderControl(automaticUpdates: false, phase: phase))
            #expect(!UpdatePresentation.showsHeaderControl(automaticUpdates: true, phase: phase))
        }
    }

    @Test func manualModeOffersDownloadAndInstall() {
        #expect(UpdatePresentation.manualAction(
            automaticUpdates: false,
            phase: .available(version: "0.4.0")
        ) == .download)
        #expect(UpdatePresentation.manualAction(
            automaticUpdates: false,
            phase: .ready(version: "0.4.0")
        ) == .install)
        #expect(UpdatePresentation.showsManualInstallControls(
            automaticUpdates: false,
            phase: .ready(version: "0.4.0")
        ))
    }

    @Test func automaticModeOffersNoButtons() {
        for phase in [
            UpdatePhase.available(version: "0.4.0"),
            .ready(version: "0.4.0"),
            .installOnQuit(version: "0.4.0"),
        ] {
            #expect(UpdatePresentation.manualAction(automaticUpdates: true, phase: phase) == .none)
            #expect(!UpdatePresentation.showsManualInstallControls(automaticUpdates: true, phase: phase))
        }
    }

    @Test func installOnQuitBelongsToAutomaticMode() {
        #expect(UpdatePresentation.installsOnQuit(
            automaticUpdates: true,
            phase: .installOnQuit(version: "0.4.0")
        ))
        #expect(!UpdatePresentation.installsOnQuit(
            automaticUpdates: false,
            phase: .installOnQuit(version: "0.4.0")
        ))
        #expect(!UpdatePresentation.installsOnQuit(
            automaticUpdates: true,
            phase: .ready(version: "0.4.0")
        ))
    }
}
