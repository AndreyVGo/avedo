import AvedoCore
import AvedoData
import Foundation
import Testing
@testable import Avedo

/// Запуск приложения приводит служебные файлы обновления к запущенной сборке:
/// заметки ждут установки и показываются один раз после неё, а уже
/// установленный или устаревший архив удаляется. Скачанный архив и кнопка
/// установки — принадлежность ручного режима, поэтому помощник выключает
/// автообновление.
@MainActor
struct UpdateLaunchReconciliationTests {
    private struct Sandbox {
        let folder: URL
        let updates: URL
        let packageStore: PendingUpdatePackageStore
        let notesStore: PendingUpdateNotesStore
        let preferences: UpdatePreferences
        let defaultsSuite: String
        let defaults: UserDefaults
    }

    private func makeSandbox() throws -> Sandbox {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-update-launch-\(UUID().uuidString)", isDirectory: true)
        let updates = folder.appendingPathComponent("updates", isDirectory: true)
        try FileManager.default.createDirectory(at: updates, withIntermediateDirectories: true)
        let suite = "avedo-update-launch-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return Sandbox(
            folder: folder,
            updates: updates,
            packageStore: PendingUpdatePackageStore(directory: updates),
            notesStore: PendingUpdateNotesStore(
                fileURL: updates.appendingPathComponent(PendingUpdateNotesStore.fileName)
            ),
            preferences: UpdatePreferences(defaults: defaults),
            defaultsSuite: suite,
            defaults: defaults
        )
    }

    private func cleanUp(_ sandbox: Sandbox) {
        try? FileManager.default.removeItem(at: sandbox.folder)
        sandbox.defaults.removePersistentDomain(forName: sandbox.defaultsSuite)
    }

    private func seed(
        _ sandbox: Sandbox,
        packageVersion: String = "0.4.0",
        packageBuild: String = "8",
        notesBuild: String? = "8"
    ) throws {
        let download = sandbox.folder.appendingPathComponent("download.zip")
        try Data("архив".utf8).write(to: download)
        let package = CachedUpdatePackage(
            shortVersion: packageVersion,
            buildVersion: packageBuild,
            minimumSystemVersion: "13.0",
            hardwareRequirements: "arm64",
            contentLength: 5,
            edSignature: "signature",
            archiveName: "update-\(packageVersion)-\(packageBuild).zip",
            notes: "### Русский\nАвтообновление."
        )
        try sandbox.packageStore.save(package, archiveAt: download)
        try sandbox.notesStore.save(UpdateReleaseNotes(
            version: packageVersion,
            text: "### Русский\nАвтообновление.",
            buildVersion: notesBuild
        ))
    }

    private func updater(
        _ sandbox: Sandbox,
        version: String = "0.4.0",
        build: String,
        enabled: Bool = true,
        automaticUpdates: Bool = false
    ) -> AvedoUpdater {
        // Скачанный архив и кнопка установки относятся к ручному режиму.
        sandbox.preferences.automaticUpdates = automaticUpdates
        return AvedoUpdater(
            enabled: enabled,
            preferences: sandbox.preferences,
            notesStore: sandbox.notesStore,
            packageStore: sandbox.packageStore,
            runningBuild: UpdateBuild(shortVersion: version, buildVersion: build)
        )
    }

    private func files(in sandbox: Sandbox) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: sandbox.updates.path).sorted()
    }

    @Test func exitBeforeInstallDoesNotShowOrConsumeNotes() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seed(sandbox)

        let first = updater(sandbox, build: "7")
        #expect(!first.showsReleaseNotes)
        #expect(first.notes == nil)
        #expect(first.phase == .ready(version: "0.4.0"))

        // Повторный запуск без установки — та же картина: заметки не показаны и не удалены.
        let second = updater(sandbox, build: "7")
        #expect(!second.showsReleaseNotes)
        #expect(sandbox.notesStore.load() != nil)
        #expect(sandbox.preferences.shouldPresentNotes(for: "0.4.0", build: "8"))
        #expect(sandbox.packageStore.load() != nil)
        #expect(try files(in: sandbox) == ["pending-release-notes.json", "pending-update.json", "update-0.4.0-8.zip"])
    }

    @Test func installedBuildShowsNotesOnceAndClearsUpdates() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seed(sandbox)

        let first = updater(sandbox, build: "8")
        #expect(first.showsReleaseNotes)
        #expect(first.notes?.version == "0.4.0")
        #expect(first.notes?.buildVersion == "8")
        #expect(first.phase == .idle)
        #expect(sandbox.notesStore.load() == nil)
        #expect(!sandbox.preferences.shouldPresentNotes(for: "0.4.0", build: "8"))
        #expect(sandbox.packageStore.load() == nil)
        #expect(try files(in: sandbox).isEmpty)

        let relaunch = updater(sandbox, build: "8")
        #expect(!relaunch.showsReleaseNotes)
        #expect(try files(in: sandbox).isEmpty)
    }

    @Test func installedPackageIsRemovedWithoutNotes() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        let download = sandbox.folder.appendingPathComponent("download.zip")
        try Data("архив".utf8).write(to: download)
        try sandbox.packageStore.save(
            CachedUpdatePackage(
                shortVersion: "0.4.0",
                buildVersion: "8",
                contentLength: 5,
                edSignature: "signature",
                archiveName: "update-0.4.0-8.zip"
            ),
            archiveAt: download
        )

        _ = updater(sandbox, build: "8")
        #expect(try files(in: sandbox).isEmpty)
    }

    @Test func alreadyShownNotesAreClearedWithoutShowingWindow() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try sandbox.notesStore.save(UpdateReleaseNotes(
            version: "0.4.0",
            text: "### Русский\nОбновление.",
            buildVersion: "8"
        ))
        sandbox.preferences.markNotesPresented(for: "0.4.0", build: "8")

        let current = updater(sandbox, build: "8")
        #expect(!current.showsReleaseNotes)
        #expect(sandbox.notesStore.load() == nil)
        #expect(try files(in: sandbox).isEmpty)
    }

    @Test func notesForOlderBuildAreDiscarded() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try sandbox.notesStore.save(UpdateReleaseNotes(
            version: "0.4.0",
            text: "### Русский\nСтарые заметки.",
            buildVersion: "7"
        ))

        let installed = updater(sandbox, build: "8")
        #expect(!installed.showsReleaseNotes)
        #expect(sandbox.notesStore.load() == nil)
    }

    @Test func disabledUpdaterLeavesNotesForRealLaunch() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seed(sandbox)

        let render = updater(sandbox, build: "8", enabled: false)
        #expect(!render.showsReleaseNotes)
        #expect(sandbox.notesStore.load() != nil)
        #expect(sandbox.preferences.shouldPresentNotes(for: "0.4.0", build: "8"))

        let real = updater(sandbox, build: "8")
        #expect(real.showsReleaseNotes)
    }

    @Test func installedAndRelaunchedClearsPackageCache() throws {
        let sandbox = try makeSandbox()
        defer { cleanUp(sandbox) }
        try seed(sandbox)

        let current = updater(sandbox, build: "7")
        #expect(sandbox.packageStore.load() != nil)
        current.installedAndRelaunched(true)
        #expect(sandbox.packageStore.load() == nil)
        // Заметки остаются для запуска новой сборки.
        #expect(sandbox.notesStore.load() != nil)
    }
}
