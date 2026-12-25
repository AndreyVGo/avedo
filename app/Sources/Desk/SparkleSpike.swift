import Foundation

#if canImport(Sparkle)
import AppKit
import Sparkle

/// Спайк Sparkle (ветки bionic/sparkle-spike и bionic/auto-update, в main не мержатся).
///
/// Включается аргументом `--sparkle-spike`: поднимает SPUUpdater, проверяет
/// обновление по SUFeedURL из Info.plist и пишет каждый шаг в файл журнала,
/// чтобы результат проверки читался без нажатий в окнах Sparkle.
///
/// Переменные окружения:
/// - `AVEDO_SPIKE_LOG` — путь журнала (по умолчанию /tmp/avedo-spike/sparkle-log.txt);
/// - `AVEDO_SPIKE_CHECK_DELAY` — задержка перед проверкой, секунды (по умолчанию 3);
/// - `AVEDO_SPIKE_BACKGROUND=1` — проверка в фоне: без диалога «доступно обновление»,
///   скачивание и установка идут сами; без переменной вызывается видимая проверка;
/// - `AVEDO_SPIKE_AUTO_QUIT=1` — после загрузки обновления закрыть приложение,
///   чтобы Sparkle попытался установить обновление при выходе;
/// - `AVEDO_SPIKE_NOTES_OUT` — путь файла, куда до перезапуска сохраняются
///   release notes из appcast item (`<description>`).
@MainActor
final class SparkleSpike: NSObject, @preconcurrency SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    static let shared = SparkleSpike()

    private var controller: SPUStandardUpdaterController?

    private let logURL: URL = {
        let path = ProcessInfo.processInfo.environment["AVEDO_SPIKE_LOG"] ?? "/tmp/avedo-spike/sparkle-log.txt"
        return URL(fileURLWithPath: path)
    }()

    static var isRequested: Bool {
        CommandLine.arguments.contains("--sparkle-spike")
    }

    func start() {
        guard controller == nil else { return }
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let feed = info["SUFeedURL"] as? String ?? "nil"
        let publicKey = info["SUPublicEDKey"] as? String ?? "nil"
        log("start version=\(version) build=\(build) bundle=\(Bundle.main.bundlePath)")
        log("feed=\(feed) publicKey=\(publicKey)")

        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: self,
            userDriverDelegate: self
        )
        self.controller = controller
        let background = ProcessInfo.processInfo.environment["AVEDO_SPIKE_BACKGROUND"] == "1"
        controller.updater.automaticallyDownloadsUpdates = true
        if background {
            controller.updater.automaticallyChecksForUpdates = true
        }
        log("updater started automaticallyDownloadsUpdates=\(controller.updater.automaticallyDownloadsUpdates) automaticallyChecks=\(controller.updater.automaticallyChecksForUpdates)")

        let delay = Double(ProcessInfo.processInfo.environment["AVEDO_SPIKE_CHECK_DELAY"] ?? "") ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            if background {
                self.log("checkForUpdatesInBackground()")
                controller.updater.checkForUpdatesInBackground()
            } else {
                self.log("checkForUpdates()")
                controller.updater.checkForUpdates()
            }
        }
    }

    private func log(_ message: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)\n"
        let data = Data(line.utf8)
        if let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? FileManager.default.createDirectory(
                at: logURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: logURL)
        }
        NSLog("sparkle-spike: %@", message)
    }

    private func describe(_ item: SUAppcastItem) -> String {
        let notes = item.itemDescription.map { "\($0.count) симв." } ?? "нет"
        return "item version=\(item.displayVersionString) build=\(item.versionString) "
            + "notes=\(notes) releaseNotesURL=\(item.releaseNotesURL?.absoluteString ?? "нет") "
            + "length=\(item.contentLength) minOS=\(item.minimumSystemVersion ?? "?")"
    }

    /// Спайк S1, вопрос 4: текст заметок берётся из appcast item
    /// (inline <description> или releaseNotesLink) и сохраняется до перезапуска,
    /// чтобы после обновления показать своё окно «Что изменилось».
    private func persistReleaseNotes(_ item: SUAppcastItem, stage: String) {
        guard let out = ProcessInfo.processInfo.environment["AVEDO_SPIKE_NOTES_OUT"],
              let notes = item.itemDescription else { return }
        let text = "version=\(item.displayVersionString) build=\(item.versionString) stage=\(stage)\n\n\(notes)"
        do {
            try text.write(toFile: out, atomically: true, encoding: .utf8)
            log("releaseNotes сохранены в \(out), \(notes.count) симв.")
        } catch {
            log("releaseNotes не сохранились: \(error.localizedDescription)")
        }
    }

    private func quitForInstallIfRequested() {
        guard ProcessInfo.processInfo.environment["AVEDO_SPIKE_AUTO_QUIT"] == "1" else { return }
        log("AUTO_QUIT: закрываю приложение через 5 с")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            NSApp.terminate(nil)
        }
    }

    // MARK: - SPUUpdaterDelegate

    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        log("didFinishLoadingAppcast items=\(appcast.items.count)")
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        log("didFindValidUpdate \(describe(item))")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        log("updaterDidNotFindUpdate error=\(error.localizedDescription)")
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        log("updaterDidNotFindUpdate")
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        log("willDownloadUpdate url=\(request.url?.absoluteString ?? "?")")
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        log("didDownloadUpdate \(describe(item))")
        quitForInstallIfRequested()
    }

    func updater(_ updater: SPUUpdater, failedToDownloadUpdate item: SUAppcastItem, error: Error) {
        log("failedToDownloadUpdate error=\(error.localizedDescription)")
    }

    func updater(_ updater: SPUUpdater, willExtractUpdate item: SUAppcastItem) {
        log("willExtractUpdate")
    }

    func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        log("didExtractUpdate")
    }

    func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
        log("willInstallUpdate \(describe(item))")
        persistReleaseNotes(item, stage: "willInstallUpdate")
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        log("didAbortWithError error=\(error.localizedDescription) \(error)")
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        log("didFinishUpdateCycleFor \(updateCheck.rawValue) error=\(error?.localizedDescription ?? "нет")")
    }

    func updater(
        _ updater: SPUUpdater,
        willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        log("willInstallUpdateOnQuit \(describe(item))")
        persistReleaseNotes(item, stage: "willInstallUpdateOnQuit")
        return true
    }

    // MARK: - SPUStandardUserDriverDelegate

    func standardUserDriverWillShowModalAlert() {
        log("standardUserDriverWillShowModalAlert")
    }

    func standardUserDriverDidShowModalAlert() {
        log("standardUserDriverDidShowModalAlert")
    }
}

#endif
