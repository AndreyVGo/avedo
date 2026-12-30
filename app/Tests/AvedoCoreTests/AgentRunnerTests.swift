import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct AgentRunnerTests {
    @Test func processRunnerCapturesStdoutStderrAndExitCode() async {
        let outcome = await ProcessAgentRunner().run(
            executable: "/bin/sh",
            arguments: ["-c", "printf out; printf err >&2; exit 7"],
            workingDirectory: nil
        )
        #expect(outcome == .finished(AgentRunResult(stdout: "out", stderr: "err", code: 7)))
    }

    @Test func processRunnerUsesWorkingDirectoryAndRejectsInvalidUTF8() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-agent-run-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let pwd = await ProcessAgentRunner().run(
            executable: "/bin/pwd",
            arguments: [],
            workingDirectory: directory.path
        )
        guard case .finished(let result) = pwd else {
            Issue.record("ожидался завершённый процесс: \(pwd)")
            return
        }
        #expect(result.code == 0)
        #expect(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix(directory.lastPathComponent))
        #expect(result.stderr.isEmpty)

        let invalid = await ProcessAgentRunner().run(
            executable: "/bin/sh",
            arguments: ["-c", "printf '\\377'"],
            workingDirectory: ""
        )
        guard case .finished(let invalidResult) = invalid else {
            Issue.record("ожидался завершённый процесс: \(invalid)")
            return
        }
        #expect(invalidResult.code == 0)
        #expect(invalidResult.stdout.isEmpty)
    }

    @Test func processRunnerReportsMissingExecutable() async {
        let missing = "/tmp/avedo-missing-agent-\(UUID().uuidString)"
        let outcome = await ProcessAgentRunner().run(
            executable: missing,
            arguments: [],
            workingDirectory: nil
        )
        guard case .failed(let message) = outcome else {
            Issue.record("ожидалась ошибка запуска: \(outcome)")
            return
        }
        #expect(message.contains(AgentCopy.launchFailed))
    }

    @Test func ptyOpenReportsMissingExecutable() {
        let missing = "/tmp/avedo-missing-pty-\(UUID().uuidString)"
        let result = ProcessAgentRunner().open(
            executable: missing,
            arguments: [],
            workingDirectory: nil,
            firstInput: "x\n",
            onOutput: { _ in },
            onFinish: {}
        )
        guard case .failed(let message) = result else {
            Issue.record("ожидалась ошибка запуска PTY")
            return
        }
        #expect(message.contains(AgentCopy.launchFailed))
    }

    @Test func ptySessionStreamsOutputAcceptsInputAndTerminates() async throws {
        var output = ""
        var finished = false
        let result = ProcessAgentRunner().open(
            executable: "/bin/cat",
            arguments: [],
            workingDirectory: nil,
            firstInput: "hello",
            onOutput: { output = $0 },
            onFinish: { finished = true }
        )
        guard case .running(let session) = result else {
            Issue.record("ожидался запуск PTY")
            return
        }
        defer { session.terminate() }
        #expect(session.arguments.isEmpty)
        #expect(session.isRunning)

        let greeting = await waitUntil { output.contains("hello") }
        #expect(greeting, "вывод: \(output)")
        session.send("bye\n")
        let echoed = await waitUntil { output.contains("bye") }
        #expect(echoed, "вывод: \(output)")
        session.send("")

        session.terminate()
        let stopped = await waitUntil { finished && !session.isRunning }
        #expect(stopped)
        session.terminate()
        session.send("after terminate")
    }

    @Test func ptySessionUsesWorkingDirectoryAndNewlineForFirstInput() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("avedo-agent-pty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        var output = ""
        let result = ProcessAgentRunner().open(
            executable: "/bin/pwd",
            arguments: [],
            workingDirectory: directory.path,
            firstInput: "",
            onOutput: { output = $0 },
            onFinish: {}
        )
        guard case .running(let session) = result else {
            Issue.record("ожидался запуск PTY")
            return
        }
        defer { session.terminate() }
        let printed = await waitUntil {
            output.contains(directory.lastPathComponent)
        }
        #expect(printed, "вывод: \(output)")
    }
}
