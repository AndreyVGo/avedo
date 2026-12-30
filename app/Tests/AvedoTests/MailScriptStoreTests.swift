import AvedoCore
import Foundation
import Testing
@testable import Avedo

/// Запуск «Почты» без настоящего приложения.
@MainActor
private final class FakeLauncher: MailAppLaunching {
    var isMailRunning: Bool
    private(set) var launches = 0

    init(running: Bool) {
        isMailRunning = running
    }

    func launchHidden() {
        launches += 1
        isMailRunning = true
    }
}

/// osascript, который отвечает заранее заданными ответами по порядку.
private final class ScriptedRunner: MailScriptRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var pending: [MailScriptReport]
    private var log: [(operation: String, timeout: TimeInterval)] = []

    init(_ reports: [MailScriptReport]) {
        pending = reports
    }

    func run(operation: String, arguments: [String], input: String, timeout: TimeInterval) -> MailScriptReport {
        lock.lock()
        log.append((operation, timeout))
        let report = pending.isEmpty ? MailScriptReport.fail(.failed("нет ответа")) : pending.removeFirst()
        lock.unlock()
        return report
    }

    var operations: [String] {
        lock.lock()
        defer { lock.unlock() }
        return log.map(\.operation)
    }

    var timeouts: [TimeInterval] {
        lock.lock()
        defer { lock.unlock() }
        return log.map(\.timeout)
    }
}

@MainActor
struct MailScriptStoreTests {
    private static let pictureJSON = """
    {"mailboxes":[{"account":"iCloud","name":"INBOX","inbox":true,"unread":3}],\
    "mailbox":{"account":"iCloud","name":"INBOX","inbox":true,"unread":3},\
    "letters":[{"id":1,"subject":"План","sender":"a@b.c","received":100,"read":false,"flagged":false}],\
    "senders":[]}
    """

    private func store(_ runner: ScriptedRunner, launcher: FakeLauncher) -> MailScriptStore {
        MailScriptStore(
            runner: runner,
            launcher: launcher,
            readinessAttempts: 3,
            readinessDelay: .milliseconds(1),
            loadTimeout: 90
        )
    }

    private func load(_ store: MailScriptStore) async -> MailLoadResult {
        await withCheckedContinuation { continuation in
            store.load(mailboxID: nil) { result in
                continuation.resume(returning: result)
            }
        }
    }

    private func probe(_ store: MailScriptStore) async -> MailIssue? {
        await withCheckedContinuation { continuation in
            store.probe { issue in
                continuation.resume(returning: issue)
            }
        }
    }

    @Test func loadReadsPictureWithoutPermissionPrecheck() async {
        let runner = ScriptedRunner([.success(Self.pictureJSON)])
        let launcher = FakeLauncher(running: true)
        let result = await load(store(runner, launcher: launcher))

        guard case .picture(let picture) = result else {
            Issue.record("ожидали снимок почты, получили \(result)")
            return
        }
        #expect(picture.letters.count == 1)
        #expect(picture.mailboxes.count == 1)
        #expect(picture.mailboxID == MailIdentity.mailbox(account: "iCloud", name: "INBOX"))
        #expect(runner.operations == ["load"])
        #expect(runner.timeouts == [90])
        #expect(launcher.launches == 0)
    }

    @Test func loadLaunchesMailInBackgroundAndWaitsForPing() async {
        let runner = ScriptedRunner([
            .fail(.notRunning, stderr: "Application isn't running. (-600)"),
            .success("pong"),
            .success(Self.pictureJSON),
        ])
        let launcher = FakeLauncher(running: false)
        let result = await load(store(runner, launcher: launcher))

        #expect(launcher.launches == 1)
        #expect(runner.operations == ["ping", "ping", "load"])
        guard case .picture = result else {
            Issue.record("после фонового запуска ожидали снимок, получили \(result)")
            return
        }
    }

    @Test func loadStopsAtDeniedPermission() async {
        let runner = ScriptedRunner([.fail(.automationDenied, stderr: "-1743")])
        let launcher = FakeLauncher(running: false)
        let result = await load(store(runner, launcher: launcher))

        #expect(launcher.launches == 1)
        #expect(runner.operations == ["ping"])
        #expect(result == .failure(.automationDenied))
    }

    @Test func loadReportsTimeout() async {
        let runner = ScriptedRunner([.fail(.timedOut)])
        let launcher = FakeLauncher(running: true)
        let result = await load(store(runner, launcher: launcher))

        #expect(result == .failure(.timedOut))
    }

    @Test func loadRetriesOnceWhenMailClosedBetweenChecks() async {
        let runner = ScriptedRunner([
            .fail(.notRunning),
            .success(Self.pictureJSON),
        ])
        let launcher = FakeLauncher(running: true)
        let result = await load(store(runner, launcher: launcher))

        #expect(runner.operations == ["load", "load"])
        guard case .picture = result else {
            Issue.record("ожидали повторное чтение, получили \(result)")
            return
        }
    }

    @Test func loadReportsParseFailureSeparately() async {
        let runner = ScriptedRunner([.success("не json")])
        let launcher = FakeLauncher(running: true)
        let result = await load(store(runner, launcher: launcher))

        #expect(result == .failure(.failed("не удалось разобрать ответ «Почты»")))
    }

    @Test func probeReportsReadyWhenMailAnswers() async {
        let runner = ScriptedRunner([.success("pong")])
        let launcher = FakeLauncher(running: true)
        let issue = await probe(store(runner, launcher: launcher))

        #expect(issue == nil)
        #expect(runner.operations == ["ping"])
    }

    @Test func probeLaunchesMailWhenClosed() async {
        // Первый ping — ожидание готовности после запуска, второй — сама проверка.
        let runner = ScriptedRunner([.success("pong"), .success("pong")])
        let launcher = FakeLauncher(running: false)
        let issue = await probe(store(runner, launcher: launcher))

        #expect(issue == nil)
        #expect(launcher.launches == 1)
        #expect(runner.operations == ["ping", "ping"])
    }

    @Test func probeKeepsReasonWhenMailNeverAnswers() async {
        let runner = ScriptedRunner([
            .fail(.failed("нет Почты")),
            .fail(.failed("нет Почты")),
            .fail(.failed("нет Почты")),
        ])
        let launcher = FakeLauncher(running: false)
        let issue = await probe(store(runner, launcher: launcher))

        #expect(issue == .failed("нет Почты"))
        #expect(runner.operations.count == 3)
    }
}
