import Foundation
import Sparkle

/// Свой драйвер Sparkle: окна и диалоги Sparkle не показываются.
///
/// Драйвер только передаёт события контроллеру. В ручном режиме установка
/// начинается, когда владелец нажимает «Обновить» или «Обновить и
/// перезапустить». В автообновлении Sparkle сам скачивает и готовит
/// установку, а ставит её при выходе — без окон и перезапуска посреди работы.
@MainActor
final class AvedoUpdateUserDriver: NSObject, SPUUserDriver {
    private weak var owner: AvedoUpdater?

    init(owner: AvedoUpdater) {
        self.owner = owner
        super.init()
    }

    func show(
        _ request: SPUUpdatePermissionRequest,
        reply: @escaping (SUUpdatePermissionResponse) -> Void
    ) {
        let automatic = owner?.automaticUpdates ?? true
        reply(SUUpdatePermissionResponse(
            automaticUpdateChecks: automatic,
            automaticUpdateDownloading: automatic ? NSNumber(value: true) : NSNumber(value: false),
            sendSystemProfile: false
        ))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        owner?.userInitiatedCheckStarted(cancellation: cancellation)
    }

    func showUpdateFound(
        with appcastItem: SUAppcastItem,
        state: SPUUserUpdateState,
        reply: @escaping (SPUUserUpdateChoice) -> Void
    ) {
        owner?.updateFound(item: appcastItem, state: state, reply: reply)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {
        owner?.releaseNotesDownloaded(downloadData)
    }

    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

    func showUpdateNotFoundWithError(_ error: Error) async {
        owner?.updateNotFound(error: error)
    }

    func showUpdaterError(_ error: Error) async {
        owner?.updaterFailed(error)
    }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        owner?.downloadInitiated(cancellation: cancellation)
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
        owner?.downloadProgress(
            received: 0,
            expected: expectedContentLength > 0 ? Int64(clamping: expectedContentLength) : nil
        )
    }

    func showDownloadDidReceiveData(ofLength length: UInt64) {
        owner?.downloadProgress(received: Int64(clamping: length), expected: nil)
    }

    func showDownloadDidStartExtractingUpdate() {
        owner?.extractionStarted()
    }

    func showExtractionReceivedProgress(_ progress: Double) {
        owner?.extractionProgress(progress)
    }

    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        owner?.readyToInstall(reply: reply)
    }

    func showInstallingUpdate(
        withApplicationTerminated applicationTerminated: Bool,
        retryTerminatingApplication: @escaping () -> Void
    ) {
        owner?.installingStarted(version: nil)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool) async {
        owner?.installedAndRelaunched(relaunched)
    }

    func dismissUpdateInstallation() {
        owner?.installationDismissed()
    }
}
