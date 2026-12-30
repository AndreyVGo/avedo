import AvedoCore
import AvedoData
import Foundation
import Testing
@testable import Avedo

/// Режим автообновления: тихая установка при выходе без кнопок и окон;
/// ручной режим: скачанный архив ждёт нажатия «Обновить и перезапустить».
@MainActor
struct UpdateAutomaticModeTests {
    private struct Sandbox {
        let folder: URL
        let updates: URL
        let packageStore: PendingUpdatePackageStore
        let notesStore: PendingUpdateNotesStore
        let preferences: UpdatePreferences
        let defaultsSuite: String
        let defaults: UserDefaults
    }

    private func makeSandbox(automaticUpdates: Bool = true) throws -> Sandbox {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-auto-\(UUID().uuidString)", isDirectory: true)
        let updates = folder.appendingPathComponent("updates", isDirectory: true)
        try FileManager.default.createDirectory(at: updates, withIntermediateDirectories: true)
        let suite = "avedo-update-auto-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let preferences = UpdatePreferences(defaults: defaults)
        preferences.automaticUpdates = automaticUpdates
        return Sandbox(
            folder: folder,
            updates: updates,
            packageStore: PendingUpdatePackageStore(directory: updates),
            notesStore: PendingUpdateNotesStore(
                fileURL: updates.appendingPathComponent(PendingUpdateNotesStore.fileName)
            ),
            preferences: preferences,
            defaultsSuite: suite,
            defaults: defaults
        )
    }

    private func cleanUp(_ sandbox: Sandbox) {
        try? FileManager.default.removeItem(at: sandbox.folder)
        sandbox.defaults.removePersistentDomain(forName: sandbox.defaultsSuite)
    }

    private func seedArchive(_ sandbox: Sandbox, version: String = "0.4.0", build: String = "8") throws {
        let download = sandbox.folder.appendingPathComponent("download.zip")
        try Data("архив".utf8).write(to: download)
        try sandbox.packageStore.save(
            CachedUpdatePackage(
                shortVersion: version,
                buildVersion: build,
                contentLength: 5,
                edSignature: "signature",
                archiveName: "update-\(version)-\(build).zip",
                notes: "### Русский\nТихая установка."
            ),
            archiveAt: download
        )
    }

    private func updater(
        _ sandbox: Sandbox,
        version: String = "0.4.0",
        build: String,
        enabled: Bool = true
    ) -> AvedoUpdater {
        AvedoUpdater(
            enabled: enabled,
            preferences: sandbox.preferences,
            notesStore: sandbox.notesStore,
            packageStore: sandbox.packageStore,
            runningBuild: UpdateBuild(shortVersion: version, buildVersion: build)
        )
    }

    @Test func automaticModeHidesHeaderAndIgnoresManualArchive() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seedArchive(sandbox)

        let updates = updater(sandbox, build: "7")
        #expect(updates.automaticUpdates)
        #expect(updates.phase == .idle)
        #expect(!updates.showsHeaderControl)
        #expect(!updates.showsManualInstallControls)
        #expect(!updates.installsOnQuit)
        // Ручной архив в автообновлении не нужен: Sparkle скачивает сам.
        #expect(sandbox.packageStore.load() == nil)
        #expect(!updates.showsReleaseNotes)
    }

    @Test func automaticModePlansInstallOnQuitAndNotesWaitForNewBuild() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }

        let updates = updater(sandbox, build: "7")
        updates.installOnQuitScheduled(
            version: "0.4.0",
            build: "8",
            notes: "### Русский\nТихая установка при выходе."
        )
        #expect(updates.phase == .installOnQuit(version: "0.4.0"))
        #expect(updates.installsOnQuit)
        #expect(!updates.showsHeaderControl)
        #expect(!updates.showsManualInstallControls)
        #expect(updates.statusText == "Обновление 0.4.0 готово · установится при выходе")
        // Заметки сохранены до установки, но окно до запуска новой сборки не открывается.
        #expect(!updates.showsReleaseNotes)
        #expect(updates.notes == nil)
        #expect(sandbox.notesStore.load()?.buildVersion == "8")

        // Выход и запуск старой сборки: заметки ждут установки.
        let oldBuild = updater(sandbox, build: "7")
        #expect(!oldBuild.showsReleaseNotes)
        #expect(sandbox.notesStore.load() != nil)
        #expect(sandbox.preferences.shouldPresentNotes(for: "0.4.0", build: "8"))

        // Запуск новой сборки: окно один раз.
        let installed = updater(sandbox, build: "8")
        #expect(installed.showsReleaseNotes)
        #expect(installed.notes?.buildVersion == "8")
        #expect(sandbox.notesStore.load() == nil)
        #expect(!sandbox.preferences.shouldPresentNotes(for: "0.4.0", build: "8"))

        let relaunch = updater(sandbox, build: "8")
        #expect(!relaunch.showsReleaseNotes)
    }

    @Test func automaticModeKeepsQuietOnInstallOnQuitWithoutNotes() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }

        let updates = updater(sandbox, build: "7")
        updates.installOnQuitScheduled(version: "0.4.0", build: "8", notes: nil)
        #expect(updates.phase == .installOnQuit(version: "0.4.0"))
        #expect(sandbox.notesStore.load() == nil)
    }

    @Test func manualModeKeepsArchiveAndWaitsForButton() throws {
        let sandbox = try makeSandbox(automaticUpdates: false)
        defer { cleanUp(sandbox) }
        try seedArchive(sandbox)

        let updates = updater(sandbox, build: "7")
        #expect(!updates.automaticUpdates)
        #expect(updates.phase == .ready(version: "0.4.0"))
        #expect(updates.showsHeaderControl)
        #expect(updates.showsManualInstallControls)
        #expect(!updates.installsOnQuit)
        // Архив остаётся готовым к установке по кнопке, а не ставится сам.
        #expect(sandbox.packageStore.load() != nil)
        updates.appDidBecomeActive()
        #expect(updates.phase == .ready(version: "0.4.0"))
        // В ручном режиме установка при выходе не планируется.
        updates.installOnQuitScheduled(version: "0.4.0", build: "8", notes: "### Русский\nОбновление.")
        #expect(updates.phase == .ready(version: "0.4.0"))
        #expect(sandbox.notesStore.load() == nil)
    }

    @Test func manualModeSchedulesQuitInstallOnlyAfterSwitchingOn() throws {
        let sandbox = try makeSandbox(automaticUpdates: false)
        defer { cleanUp(sandbox) }
        try seedArchive(sandbox)

        let updates = updater(sandbox, build: "7")
        #expect(updates.phase == .ready(version: "0.4.0"))
        updates.automaticUpdates = true
        #expect(sandbox.preferences.automaticUpdates)
        #expect(updates.phase == .idle)
        #expect(!updates.showsHeaderControl)
        #expect(sandbox.packageStore.load() == nil)
    }

    @Test func preparedInstallStaysScheduledWhenAutomaticUpdatesTurnOff() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }

        let updates = updater(sandbox, build: "7")
        updates.installOnQuitScheduled(version: "0.4.0", build: "8", notes: "### Русский\nОбновление.")
        updates.automaticUpdates = false
        #expect(!sandbox.preferences.automaticUpdates)
        #expect(!updates.automaticUpdates)
        // Подготовленную Sparkle установку отменить нельзя: выход её выполнит.
        #expect(updates.phase == .installOnQuit(version: "0.4.0"))

        updates.automaticUpdates = true
        #expect(sandbox.preferences.automaticUpdates)
        #expect(updates.phase == .installOnQuit(version: "0.4.0"))
        #expect(!updates.showsHeaderControl)
    }

    @Test func sparkleSeesInstallOnQuitDelegate() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        let updates = updater(sandbox, build: "7")
        // Метод должен быть виден Sparkle как делегат установки при выходе.
        let selector = NSSelectorFromString("updater:willInstallUpdateOnQuit:immediateInstallationBlock:")
        #expect(updates.responds(to: selector))
    }

    @Test func disabledRunKeepsManualArchive() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seedArchive(sandbox)

        // Проверочный запуск не трогает скачанный архив.
        let render = updater(sandbox, build: "7", enabled: false)
        #expect(render.phase == .idle)
        #expect(sandbox.packageStore.load() != nil)
    }

    @Test func disabledUpdaterDoesNotPlanInstallOnQuit() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }

        let render = updater(sandbox, build: "7", enabled: false)
        render.installOnQuitScheduled(version: "0.4.0", build: "8", notes: "### Русский\nОбновление.")
        #expect(render.phase == .idle)
        #expect(sandbox.notesStore.load() == nil)
    }
}
