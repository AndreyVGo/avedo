import Darwin
import Foundation

public struct AgentRunResult: Equatable, Sendable {
    public var stdout: String
    public var stderr: String
    public var code: Int32

    public init(stdout: String, stderr: String, code: Int32) {
        self.stdout = stdout
        self.stderr = stderr
        self.code = code
    }
}

public enum AgentRunOutcome: Equatable, Sendable {
    case finished(AgentRunResult)
    case failed(String)
}

public enum AgentLaunch {
    public static func sessionArguments(for command: AgentCommand) -> [String] {
        let drop = Set(command.oneShotFlags)
        return command.arguments.filter { !drop.contains($0) }
    }
}

public enum AgentOpenResult: Sendable {
    case running(PTYAgentSession)
    case failed(String)
}

public final class PTYAgentSession: @unchecked Sendable {
    public let arguments: [String]
    public private(set) var output = ""
    public var onOutput: (@MainActor @Sendable (String) -> Void)?
    public var onFinish: (@MainActor @Sendable () -> Void)?

    private var master: Int32 = -1
    private var process: Process?
    private let lock = NSLock()
    private var finished = false
    private var flushScheduled = false

    public init(arguments: [String]) {
        self.arguments = arguments
    }

    public var isRunning: Bool {
        process?.isRunning ?? false
    }

    public func send(_ text: String) {
        guard master >= 0, !text.isEmpty else { return }
        let data = Data(text.utf8)
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let count = Darwin.write(master, base.advanced(by: sent), raw.count - sent)
                if count <= 0 { break }
                sent += count
            }
        }
    }

    public func terminate() {
        let running = process
        running?.terminate()
        closeMaster()
        finish()
        if let running, running.isRunning {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
                if running.isRunning {
                    kill(running.processIdentifier, SIGKILL)
                }
            }
        }
    }

    fileprivate func start(
        executable: String,
        workingDirectory: String?,
        firstInput: String
    ) -> String? {
        var masterFD: Int32 = -1
        var slaveFD: Int32 = -1
        var size = winsize(ws_row: 24, ws_col: 80, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&masterFD, &slaveFD, nil, nil, &size) == 0 else {
            return deskLocalized("\(AgentCopy.launchFailed) нет терминала")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory, !workingDirectory.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }
        let slave = FileHandle(fileDescriptor: slaveFD, closeOnDealloc: false)
        process.standardInput = slave
        process.standardOutput = slave
        process.standardError = slave
        process.terminationHandler = { [weak self] _ in
            self?.finish()
        }
        do {
            try process.run()
        } catch {
            close(slaveFD)
            close(masterFD)
            return "\(AgentCopy.launchFailed) \(error.localizedDescription)"
        }
        close(slaveFD)
        self.process = process
        self.master = masterFD
        readLoop()
        let line = firstInput.hasSuffix("\n") ? firstInput : firstInput + "\n"
        send(line)
        return nil
    }

    private func readLoop() {
        let masterFD = master
        Thread.detachNewThread { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 4096)
            while true {
                let count = Darwin.read(masterFD, &buffer, buffer.count)
                if count <= 0 { break }
                let text = String(decoding: buffer.prefix(count), as: UTF8.self)
                self?.append(text)
            }
            self?.finish()
        }
    }

    private func append(_ chunk: String) {
        lock.lock()
        output += chunk
        let hasCallback = onOutput != nil
        let shouldSchedule = hasCallback && !flushScheduled
        if shouldSchedule { flushScheduled = true }
        lock.unlock()
        guard shouldSchedule else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.flushOutput()
        }
    }

    private func flushOutput() {
        lock.lock()
        flushScheduled = false
        let snapshot = output
        let callback = onOutput
        lock.unlock()
        guard let callback else { return }
        Task { @MainActor in
            callback(snapshot)
        }
    }

    private func finish() {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let callback = onFinish
        lock.unlock()
        closeMaster()
        guard let callback else { return }
        Task { @MainActor in
            callback()
        }
    }

    private func closeMaster() {
        if master >= 0 {
            close(master)
            master = -1
        }
    }
}

public protocol AgentRunning: Sendable {
    func run(executable: String, arguments: [String], workingDirectory: String?) async -> AgentRunOutcome
    func open(
        executable: String,
        arguments: [String],
        workingDirectory: String?,
        firstInput: String,
        onOutput: @escaping @MainActor @Sendable (String) -> Void,
        onFinish: @escaping @MainActor @Sendable () -> Void
    ) -> AgentOpenResult
}

public struct ProcessAgentRunner: AgentRunning {
    public init() {}

    public func run(executable: String, arguments: [String], workingDirectory: String?) async -> AgentRunOutcome {
        await Task.detached(priority: .userInitiated) {
            await ProcessAgentRunner.execute(
                executable: executable,
                arguments: arguments,
                workingDirectory: workingDirectory
            )
        }.value
    }

    public func open(
        executable: String,
        arguments: [String],
        workingDirectory: String?,
        firstInput: String,
        onOutput: @escaping @MainActor @Sendable (String) -> Void,
        onFinish: @escaping @MainActor @Sendable () -> Void
    ) -> AgentOpenResult {
        let session = PTYAgentSession(arguments: arguments)
        session.onOutput = onOutput
        session.onFinish = onFinish
        if let message = session.start(
            executable: executable,
            workingDirectory: workingDirectory,
            firstInput: firstInput
        ) {
            return .failed(message)
        }
        return .running(session)
    }

    private static func execute(
        executable: String,
        arguments: [String],
        workingDirectory: String?
    ) async -> AgentRunOutcome {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        if let workingDirectory, !workingDirectory.isEmpty {
            process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        }
        let output = Pipe()
        let error = Pipe()
        process.standardOutput = output
        process.standardError = error
        do {
            try process.run()
        } catch {
            return .failed("\(AgentCopy.launchFailed) \(error.localizedDescription)")
        }
        let stdoutHandle = output.fileHandleForReading
        let stderrHandle = error.fileHandleForReading
        async let stdoutData = Task.detached { stdoutHandle.readDataToEndOfFile() }.value
        async let stderrData = Task.detached { stderrHandle.readDataToEndOfFile() }.value
        process.waitUntilExit()
        let stdout = String(data: await stdoutData, encoding: .utf8) ?? ""
        let stderr = String(data: await stderrData, encoding: .utf8) ?? ""
        return .finished(AgentRunResult(stdout: stdout, stderr: stderr, code: process.terminationStatus))
    }
}
