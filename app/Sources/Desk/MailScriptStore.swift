import AppKit
import ApplicationServices
import DeskCore

@MainActor
final class MailScriptStore: MailStoring {
    private let queue: MailScriptQueue
    private var consentGranted = false

    init(runner: any MailScriptRunning = MailScriptRunner()) {
        queue = MailScriptQueue(runner: runner)
    }

    func load(mailboxID: String?, update: @escaping @MainActor (MailPicture?) -> Void) {
        guard consent(ask: true) else {
            update(nil)
            return
        }
        let parts = mailboxID.flatMap(MailIdentity.splitMailbox)
        runString("load", [parts?.account ?? "", parts?.name ?? ""]) { text in
            update(text.flatMap(MailExchange.picture(from:)))
        }
    }

    func letter(_ id: String, update: @escaping @MainActor (DeskLetterBody?) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(nil)
            return
        }
        let mailboxID = MailIdentity.mailbox(account: parts.account, name: parts.name)
        runString("letter", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap { MailExchange.letter(from: $0, mailboxID: mailboxID) })
        }
    }

    func indexBody(_ id: String, update: @escaping @MainActor (String?) -> Void) {
        guard consent(ask: false), let parts = letterParts(id) else {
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
        guard consent(ask: true), let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("reply", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func compose(update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard consent(ask: true) else {
            update(nil)
            return
        }
        runString("compose") { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func write(_ outgoing: DeskOutgoing, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard consent(ask: true) else {
            update(nil)
            return
        }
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
        guard consent(ask: true), !id.isEmpty else {
            update(false)
            return
        }
        runBool("send", [id], update: update)
    }

    func replyAll(to id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("replyAll", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func forward(_ id: String, update: @escaping @MainActor (DeskOutgoing?) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(nil)
            return
        }
        runString("forward", [parts.account, parts.name, parts.messageID]) { text in
            update(text.flatMap(MailExchange.outgoing(from:)))
        }
    }

    func setRead(_ id: String, read: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("setRead", [parts.account, parts.name, parts.messageID, read ? "1" : "0"], update: update)
    }

    func setFlagged(_ id: String, flagged: Bool, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("setFlagged", [parts.account, parts.name, parts.messageID, flagged ? "1" : "0"], update: update)
    }

    func remove(_ id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("remove", [parts.account, parts.name, parts.messageID], update: update)
    }

    func move(_ id: String, to mailboxID: String, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true),
              let parts = letterParts(id),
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
        guard consent(ask: true), let parts = MailIdentity.splitMailbox(mailboxID) else {
            update(false)
            return
        }
        runBool("markAllRead", [parts.account, parts.name], update: update)
    }

    func saveAttachment(letterID: String, index: Int, to path: String, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), let parts = letterParts(letterID) else {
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
        guard consent(ask: true), !outgoingID.isEmpty else {
            update(false)
            return
        }
        runBool("attach", [outgoingID, path], update: update)
    }

    func setFlagIndex(_ id: String, index: Int, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), let parts = letterParts(id) else {
            update(false)
            return
        }
        runBool("flagColor", [parts.account, parts.name, parts.messageID, String(index)], update: update)
    }

    func signatures(update: @escaping @MainActor ([DeskSignature]) -> Void) {
        guard consent(ask: true) else {
            update([])
            return
        }
        runString("signatures") { text in
            update(text.flatMap(MailExchange.signatures(from:)) ?? [])
        }
    }

    private func runString(
        _ operation: String,
        _ arguments: [String] = [],
        input: String = "",
        timeout: TimeInterval = 60,
        update: @escaping @MainActor (String?) -> Void
    ) {
        let queue = queue
        Task { [weak self] in
            let text = await queue.run(
                operation: operation,
                arguments: arguments,
                input: input,
                timeout: timeout
            )
            if text == nil {
                self?.consentGranted = false
            }
            update(text)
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

    private func consent(ask: Bool) -> Bool {
        if consentGranted { return true }
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.mail")
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
        let ok = status == noErr
        consentGranted = ok
        return ok
    }
}
