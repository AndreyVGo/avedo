import AppKit
import ApplicationServices
import DeskCore

/// Чтение и действия «Почты» через JXA.
///
/// Права TCC заранее не проверяются: она сама даёт «нет прав» при закрытой «Почте»
/// и блокировала бы запуск. Причина сбоя берётся из stderr osascript.
@MainActor
final class MailScriptStore: MailStoring {
    private let queue: MailScriptQueue
    private let launcher: any MailAppLaunching
    /// Сколько раз проверить готовность «Почты» после фонового запуска.
    private let readinessAttempts: Int
    private let readinessDelay: Duration
    private let loadTimeout: TimeInterval

    init(
        runner: any MailScriptRunning = MailScriptRunner(),
        launcher: (any MailAppLaunching)? = nil,
        readinessAttempts: Int = 40,
        readinessDelay: Duration = .milliseconds(500),
        loadTimeout: TimeInterval = 90
    ) {
        queue = MailScriptQueue(runner: runner)
        self.launcher = launcher ?? MailAppLauncher()
        self.readinessAttempts = max(readinessAttempts, 1)
        self.readinessDelay = readinessDelay
        self.loadTimeout = loadTimeout
    }

    func load(mailboxID: String?, update: @escaping @MainActor (MailLoadResult) -> Void) {
        let parts = mailboxID.flatMap(MailIdentity.splitMailbox)
        let arguments = [parts?.account ?? "", parts?.name ?? ""]
        Task { [weak self] in
            guard let self else { return }
            let report = await self.send("load", arguments, timeout: self.loadTimeout)
            guard let text = report.trimmedText else {
                update(.failure(report.issue ?? .failed("")))
                return
            }
            guard let picture = MailExchange.picture(from: text) else {
                update(.failure(.failed("не удалось разобрать ответ «Почты»")))
                return
            }
            update(.picture(picture))
        }
    }

    /// Проверка подключения без чтения писем: поднять «Почту» и дождаться ответа.
    func probe(update: @escaping @MainActor (MailIssue?) -> Void) {
        Task { [weak self] in
            guard let self else { return }
            switch await self.ensureReady() {
            case .ready:
                let report = await self.queue.run(operation: "ping", timeout: 15)
                update(report.issue)
            case .failed(let issue):
                update(issue)
            }
        }
    }

    func letter(_ id: String, update: @escaping @MainActor (DeskLetterBody?) -> Void) {
        guard let parts = letterParts(id) else {
            update(nil)
            return
        }
        let mailboxID = MailIdentity.mailbox(account: parts.account, name: parts.name)
        runString("letter", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap { MailExchange.letter(from: $0, mailboxID: mailboxID) })
        }
    }

    func indexBody(_ id: String, update: @escaping @MainActor (String?) -> Void) {
        guard let parts = letterParts(id) else {
            update(nil)
            return
        }
        let mailboxID = MailIdentity.mailbox(account: parts.account, name: parts.name)
        runString("letter", [parts.account, parts.name, parts.messageID], timeout: 10) { text in
            let body = text
                .flatMap { MailExchange.letter(from: $0, mailboxID: mailboxID) }
                .map(\.body)
            update(body)
        }
    }

    func reply(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("reply", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func compose(update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        runString("compose") { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func write(_ outgoing: DeskOutgoing, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        let input = MailScript.writePayload(
            subject: outgoing.subject,
            body: outgoing.body,
            to: outgoing.to,
            cc: outgoing.cc,
            bcc: outgoing.bcc,
            kind: outgoing.kind,
            sender: outgoing.sender
        )
        runString("write", [outgoing.id], input: input) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func send(id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard !id.isEmpty else {
            update(false)
            return
        }
        runBool("send", [id], update: update)
    }

    func replyAll(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("replyAll", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func forward(_ id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("forward", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("setRead", [parts.account, parts.name, parts.messageID, read ? "1" : "0"], update: update)
    }

    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("setFlagged", [parts.account, parts.name, parts.messageID, flagged ? "1" : "0"], update: update)
    }

    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("remove", [parts.account, parts.name, parts.messageID], update: update)
    }

    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(id),
              let target = MailIdentity.splitMailbox(mailboxID) else {
            update(false)
            return
        }
        runBool(
            "move",
            [parts.account, parts.name, parts.messageID, target.account, target.name],
            update: update
        )
    }

    func markAllRead(mailboxID: String, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = MailIdentity.splitMailbox(mailboxID) else {
            update(false)
            return
        }
        runBool("markAllRead", [parts.account, parts.name], update: update)
    }

    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(letterID) else {
            update(false)
            return
        }
        runBool(
            "attachment",
            [parts.account, parts.name, parts.messageID, String(index), path],
            update: update
        )
    }

    func attachFile(outgoingID: String, path: String, update: @escaping @MainActor (Bool) -> Void) {
        guard !outgoingID.isEmpty else {
            update(false)
            return
        }
        runBool("attach", [outgoingID, path], update: update)
    }

    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) {
        guard let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("flagColor", [parts.account, parts.name, parts.messageID, String(index)], update: update)
    }

    func signatures(update: @escaping @MainActor ([DeskSignature]) -> Void) {
        runString("signatures") { text in
            update(text.flatMap(MailExchange.signatures(from:)) ?? [])
        }
    }

    // MARK: - Запуск и очередь

    private enum Readiness {
        case ready
        case failed(MailIssue)
    }

    /// «Почта» должна быть запущена: AppleScript не умеет будить её из TCC-проверки.
    /// Поднимаем в фоне и ждём, пока она ответит на ping.
    private func ensureReady() async -> Readiness {
        if launcher.isMailRunning { return .ready }
        launcher.launchHidden()
        var lastIssue: MailIssue = .notRunning
        for _ in 0..<readinessAttempts {
            if Task.isCancelled { return .failed(lastIssue) }
            let report = await queue.run(operation: "ping", timeout: 5)
            if report.trimmedText == "pong" { return .ready }
            if let issue = report.issue {
                switch issue {
                case .automationDenied, .consentRequired:
                    return .failed(issue)
                default:
                    lastIssue = issue
                }
            }
            try? await Task.sleep(for: readinessDelay)
        }
        return .failed(lastIssue)
    }

    private func send(
        _ operation: String,
        _ arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60
    ) async -> MailScriptReport {
        switch await ensureReady() {
        case .failed(let issue):
            return .fail(MailScriptFailure(issue: issue), stderr: issue.message)
        case .ready:
            break
        }
        var report = await queue.run(
            operation: operation,
            arguments: arguments,
            input: input,
            timeout: timeout
        )
        if report.failure == .notRunning {
            // «Почту» закрыли между проверкой и вызовом — поднимаем ещё раз.
            if case .ready = await ensureReady() {
                report = await queue.run(
                    operation: operation,
                    arguments: arguments,
                    input: input,
                    timeout: timeout
                )
            }
        }
        return report
    }

    private func runString(
        _ operation: String,
        _ arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60,
        update: @escaping @MainActor (String?) -> Void
    ) {
        Task { [weak self] in
            guard let self else { return }
            let report = await self.send(operation, arguments, input: input, timeout: timeout)
            update(report.trimmedText)
        }
    }

    private func runBool(
        _ operation: String,
        _ arguments: [String],
        update: @escaping @MainActor (Bool) -> Void
    ) {
        runString(operation, arguments) { text in
            update(text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "true")
        }
    }

    private func letterParts(_ id: String) -> (account: String, name: String, messageID: String)? {
        MailIdentity.splitLetter(id)
    }
}
