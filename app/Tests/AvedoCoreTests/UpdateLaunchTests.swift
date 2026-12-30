import Foundation
import Testing
@testable import AvedoCore

struct UpdateLaunchTests {
    private func notes(
        version: String = "0.4.0",
        build: String? = "8",
        text: String = "### Русский\nОбновление."
    ) -> UpdateReleaseNotes {
        UpdateReleaseNotes(version: version, text: text, buildVersion: build)
    }

    private func running(version: String = "0.4.0", build: String = "8") -> UpdateBuild {
        UpdateBuild(shortVersion: version, buildVersion: build)
    }

    private func package(version: String = "0.4.0", build: String = "8") -> CachedUpdatePackage {
        CachedUpdatePackage(
            shortVersion: version,
            buildVersion: build,
            minimumSystemVersion: "13.0",
            hardwareRequirements: "arm64",
            contentLength: 5,
            edSignature: "signature",
            archiveName: "update-\(version)-\(build).zip",
            notes: "### Русский\nОбновление."
        )
    }

    // MARK: - Сравнение версии и сборки

    @Test func sameShortVersionWithNewBuildIsNewer() {
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.4.0",
            pendingBuildVersion: "8",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "7"
        ) == .newer)
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.4.0",
            pendingBuildVersion: "7",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "8"
        ) == .older)
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.4.0",
            pendingBuildVersion: "8",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "8"
        ) == .same)
    }

    @Test func shortVersionDecidesWhenBuildsDiffer() {
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.5.0",
            pendingBuildVersion: "1",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "9"
        ) == .newer)
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.3.1",
            pendingBuildVersion: "20",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "7"
        ) == .older)
    }

    @Test func buildsCompareNumericallyNotAsStrings() {
        #expect(UpdateVersionComparison.order(
            pendingShortVersion: "0.4.0",
            pendingBuildVersion: "10",
            runningShortVersion: "0.4.0",
            runningBuildVersion: "9"
        ) == .newer)
    }

    // MARK: - Заметки

    @Test func notesForNewerBuildWaitForInstallation() {
        let pending = notes()
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running(build: "7")) == .keep)
    }

    @Test func notesShowAfterInstallingTheSameBuild() {
        let pending = notes()
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running(build: "8")) == .show(pending))
    }

    @Test func notesForOlderBuildAreDiscarded() {
        let pending = notes(build: "7")
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running(build: "8")) == .discard)
    }

    @Test func notesForNewerVersionWaitForInstallation() {
        let pending = notes(version: "0.5.0", build: "1")
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running()) == .keep)
    }

    @Test func notesWithoutBuildCannotBeMatched() {
        let pending = notes(build: nil)
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running()) == .discard)
    }

    @Test func notesAreKeptWhenRunningBuildIsUnknown() {
        let pending = notes()
        #expect(UpdateLaunchPlanner.notesAction(pending: pending, running: running(version: "", build: "")) == .keep)
    }

    @Test func emptyNotesAreDiscarded() {
        #expect(UpdateLaunchPlanner.notesAction(pending: notes(text: " \n"), running: running()) == .discard)
        #expect(UpdateLaunchPlanner.notesAction(pending: nil, running: running()) == .none)
    }

    // MARK: - Скачанный архив

    @Test func cachedPackageIsKeptOnlyWhileNewerThanRunningBuild() {
        #expect(UpdateLaunchPlanner.cachedPackageAction(package(build: "8"), running: running(build: "7")) == .keep)
        #expect(UpdateLaunchPlanner.cachedPackageAction(package(build: "8"), running: running(build: "8")) == .discard)
        #expect(UpdateLaunchPlanner.cachedPackageAction(package(build: "7"), running: running(build: "8")) == .discard)
        #expect(UpdateLaunchPlanner.cachedPackageAction(
            package(version: "0.5.0", build: "1"),
            running: running(build: "8")
        ) == .keep)
    }
}
