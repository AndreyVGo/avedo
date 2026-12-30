import Foundation
import Testing
@testable import Avedo

private final class RunnerProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func record() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var calls: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

struct FinderSelectionTests {
    @Test func missingWindowOrEmptySelectionIsAnEmptyList() {
        let selection = FinderSelection(
            runner: { _, _ in
                throw FinderSelectionError.failed(
                    "execution error: Error: Error: Can't get object. (-1728)"
                )
            },
            permission: { _ in .authorized }
        )

        #expect(selection.selectedPaths() == .success([]))
        #expect(FinderSelection.parse("[]") == .success([]))
        #expect(FinderSelection.parse("   ") == .success([]))
    }

    @Test func deniedPermissionIsNotAuthorizedWithoutRunningTheScript() {
        let probe = RunnerProbe()
        let selection = FinderSelection(
            runner: { _, _ in
                probe.record()
                return "[]"
            },
            permission: { _ in .denied }
        )

        #expect(selection.selectedPaths() == .failure(.notAuthorized))
        #expect(probe.calls == 0)
    }

    @Test func consentRequiredStaysDistinct() {
        let probe = RunnerProbe()
        let selection = FinderSelection(
            runner: { _, _ in
                probe.record()
                return "[]"
            },
            permission: { _ in .consentRequired }
        )

        #expect(selection.selectedPaths() == .failure(.consentRequired))
        #expect(probe.calls == 0)
    }

    @Test func authorizationErrorsFromTheScriptKeepTheirMeaning() {
        let notAuthorized = FinderSelection(
            runner: { _, _ in
                throw FinderSelectionError.failed("Not authorized to send Apple events to Finder. (-1743)")
            },
            permission: { _ in .authorized }
        )
        #expect(notAuthorized.selectedPaths() == .failure(.notAuthorized))

        let consent = FinderSelection(
            runner: { _, _ in
                throw FinderSelectionError.failed("Not allowed to send Apple events to Finder. (-1744)")
            },
            permission: { _ in .authorized }
        )
        #expect(consent.selectedPaths() == .failure(.consentRequired))
    }

    @Test func timeoutIsReportedAsTimeout() {
        let selection = FinderSelection(
            runner: { _, _ in throw FinderSelectionError.timedOut },
            permission: { _ in .authorized }
        )

        #expect(selection.selectedPaths() == .failure(.timedOut))
    }

    @Test func emptyOutputIsAnEmptySelection() {
        let selection = FinderSelection(
            runner: { _, _ in " \n" },
            permission: { _ in .authorized }
        )

        #expect(selection.selectedPaths() == .success([]))
    }

    @Test func finderNotRunningIsReportedSeparately() {
        let selection = FinderSelection(
            runner: { _, _ in "null" },
            permission: { _ in .authorized }
        )

        #expect(selection.selectedPaths() == .failure(.finderNotRunning))
    }

    @Test func parsesPathsAndDropsEmptyValues() {
        let selection = FinderSelection(
            runner: { _, _ in #"["/tmp/первый.txt","","/tmp/второй.txt"]"# },
            permission: { _ in .authorized }
        )

        #expect(selection.selectedPaths() == .success(["/tmp/первый.txt", "/tmp/второй.txt"]))
    }
}
