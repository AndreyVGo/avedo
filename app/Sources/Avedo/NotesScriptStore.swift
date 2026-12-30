import AppKit
import ApplicationServices
import AvedoCore

@MainActor
final class NotesScriptStore: NotesStoring {
    private let queue: NotesScriptQueue
    private var consentGranted = false

    init(runner: any NotesScriptRunning = NotesScriptRunner()) {
        queue = NotesScriptQueue(runner: runner)
    }

    func load(update: @escaping @MainActor (NotesPicture?) -> Void) {
        guard consent(ask: true) else {
            update(nil)
            return
        }
        runString("load", timeout: 60) { text in
            update(text.flatMap(NotesExchange.picture(from:)))
        }
    }

    func read(id: String, update: @escaping @MainActor (AvedoNoteBody?) -> Void) {
        guard consent(ask: true), !id.isEmpty else {
            update(nil)
            return
        }
        runString("read", [id], timeout: 30) { text in
            update(text.flatMap { NotesExchange.body(from: $0, fallbackID: id) })
        }
    }

    func create(
        title: String,
        html: String,
        folderID: String?,
        update: @escaping @MainActor (AvedoNoteSummary?) -> Void
    ) {
        guard consent(ask: true) else {
            update(nil)
            return
        }
        let input = NotesScript.createPayload(title: title, html: html, folderID: folderID)
        runString("create", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.summary(from:)))
        }
    }

    func show(id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), !id.isEmpty else {
            update(false)
            return
        }
        runBool("show", [id], timeout: 30, update: update)
    }

    func update(
        id: String,
        title: String,
        html: String?,
        update: @escaping @MainActor (AvedoNoteSummary?) -> Void
    ) {
        guard consent(ask: true), !id.isEmpty else {
            update(nil)
            return
        }
        let input = NotesScript.updatePayload(id: id, title: title, html: html)
        runString("update", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.summary(from:)))
        }
    }

    func delete(id: String, update: @escaping @MainActor (Bool) -> Void) {
        guard consent(ask: true), !id.isEmpty else {
            update(false)
            return
        }
        runString("delete", [id], timeout: 30) { text in
            update(text == "true" || NotesExchange.boolValue(text))
        }
    }

    func move(
        id: String,
        folderID: String,
        update: @escaping @MainActor (AvedoNoteSummary?) -> Void
    ) {
        guard consent(ask: true), !id.isEmpty, !folderID.isEmpty else {
            update(nil)
            return
        }
        runString("move", [id, folderID], timeout: 60) { text in
            update(text.flatMap(NotesExchange.summary(from:)))
        }
    }

    func createFolder(
        name: String,
        account: String?,
        update: @escaping @MainActor (AvedoNoteFolder?) -> Void
    ) {
        guard consent(ask: true), !name.isEmpty else {
            update(nil)
            return
        }
        let input = NotesScript.folderPayload(name: name, account: account)
        runString("createFolder", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.folder(from:)))
        }
    }

    func ensureFolder(
        account: String?,
        parentID: String?,
        name: String,
        update: @escaping @MainActor (AvedoNoteFolder?) -> Void
    ) {
        guard consent(ask: true), !name.isEmpty else {
            update(nil)
            return
        }
        let input = NotesScript.ensureFolderPayload(account: account, parentID: parentID, name: name)
        runString("ensureFolder", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.folder(from:)))
        }
    }

    func renameFolder(
        id: String,
        name: String,
        update: @escaping @MainActor (AvedoNoteFolder?) -> Void
    ) {
        guard consent(ask: true), !id.isEmpty, !name.isEmpty else {
            update(nil)
            return
        }
        let input = NotesScript.renameFolderPayload(id: id, name: name)
        runString("renameFolder", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.folder(from:)))
        }
    }

    func indexNotes(
        folderID: String,
        offset: Int,
        limit: Int,
        update: @escaping @MainActor (NotesIndexedBatch?) -> Void
    ) {
        guard consent(ask: true), !folderID.isEmpty else {
            update(nil)
            return
        }
        let input = NotesScript.indexPayload(folderID: folderID, offset: offset, limit: limit)
        runString("index", input: input, timeout: 60) { text in
            update(text.flatMap(NotesExchange.indexedBatch(from:)))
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
        timeout: TimeInterval = 60,
        update: @escaping @MainActor (Bool) -> Void
    ) {
        runString(operation, arguments, timeout: timeout) { text in
            update(NotesExchange.boolValue(text))
        }
    }

    private func consent(ask: Bool) -> Bool {
        if consentGranted { return true }
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.Notes")
        let status = AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
        let ok = Self.consentAllows(status)
        consentGranted = ok
        return ok
    }

    /// `procNotFound` значит лишь, что «Заметки» ещё не запущены: запуск
    /// сделает сам AppleScript, и тогда macOS покажет обычный запрос
    /// автоматизации. Это не отказ пользователя.
    nonisolated static func consentAllows(_ status: OSStatus) -> Bool {
        status == noErr || status == procNotFound
    }
}
