import Foundation

@MainActor
private final class NotesIndexWriter {
    static let shared = NotesIndexWriter()
    static let debounce: TimeInterval = 0.7

    private let queue = DispatchQueue(label: "ru.desk.notes-index-writer", qos: .utility)
    private var tasks: [URL: Task<Void, Never>] = [:]
    private var snapshots: [URL: [String: NotesIndexEntry]] = [:]

    func schedule(_ entries: [String: NotesIndexEntry], to file: URL) {
        tasks[file]?.cancel()
        snapshots[file] = entries
        let nanos = UInt64(Self.debounce * 1_000_000_000)
        tasks[file] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self else { return }
            self.tasks[file] = nil
            guard let snapshot = self.snapshots.removeValue(forKey: file) else { return }
            self.queue.async {
                DeskModel.writeNotesIndexSnapshot(snapshot, to: file)
            }
        }
    }

    func flush(_ entries: [String: NotesIndexEntry], to file: URL) {
        let pending = tasks[file] != nil || snapshots[file] != nil
        tasks[file]?.cancel()
        tasks[file] = nil
        snapshots[file] = nil
        queue.sync {
            if pending {
                DeskModel.writeNotesIndexSnapshot(entries, to: file)
            }
        }
    }
}

private struct NotesCacheFile: Codable {
    var folders: [DeskNoteFolder]
    var notes: [DeskNoteSummary]
    var loadedAt: Double
}

private enum NotesCachePolicy {
    static let maxAge: TimeInterval = 7 * 24 * 3600
}

extension DeskModel {
    public var notesPicture: NotesPicture? {
        if case .connected(let picture) = notesLink { return picture }
        return nil
    }

    public var notesHasStore: Bool { notesStore != nil }

    public var notesFolders: [DeskNoteFolder] {
        notesPicture?.folders ?? []
    }

    private var notesIndexFile: URL? {
        if let notesIndexFileURL { return notesIndexFileURL }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Avedo", isDirectory: true).appendingPathComponent("notes-index.json")
    }

    private var notesIndexPersisting: Bool {
        notesStore != nil || notesIndexFileURL != nil
    }

    private var notesCacheURL: URL? {
        if let notesCacheFileURL { return notesCacheFileURL }
        guard let store, (store as? any StoreDirectoryProviding) != nil else { return nil }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base
            .appendingPathComponent("Avedo", isDirectory: true)
            .appendingPathComponent("notes-cache.json")
    }

    private func readNotesCache() -> NotesCacheFile? {
        guard let url = notesCacheURL,
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(NotesCacheFile.self, from: data) else { return nil }
        let age = Date().timeIntervalSince1970 - file.loadedAt
        guard age >= 0, age <= NotesCachePolicy.maxAge else { return nil }
        return file
    }

    private func writeNotesCache(_ picture: NotesPicture, at date: Date) {
        guard let url = notesCacheURL,
              let data = try? JSONEncoder().encode(NotesCacheFile(
                  folders: picture.folders,
                  notes: picture.notes,
                  loadedAt: date.timeIntervalSince1970
              )) else { return }
        DeskCacheFile.write(data, to: url)
    }

    private func removeNotesCache() {
        guard let url = notesCacheURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Единая точка присваивания списка заметок: сортировка и запись снимка.
    private func setNotesPicture(
        _ picture: NotesPicture,
        loadedAt: Date? = nil,
        persistCache: Bool = true
    ) {
        var sorted = picture
        sorted.notes.sort { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            return lhs.id < rhs.id
        }
        notesLink = .connected(sorted)
        if let loadedAt { notesLoadedAt = loadedAt }
        if persistCache {
            writeNotesCache(sorted, at: loadedAt ?? notesLoadedAt ?? Date())
        }
    }

    func loadNotesIndexIfNeeded() {
        loadNotesFolders()
        guard !notesIndexLoaded else { return }
        guard notesIndexPersisting, let file = notesIndexFile else {
            notesIndexLoaded = true
            return
        }
        notesIndexLoaded = true
        guard let data = try? Data(contentsOf: file),
              let stored = try? JSONDecoder().decode([String: NotesIndexEntry].self, from: data) else { return }
        if notesIndexEntries.isEmpty {
            notesIndexEntries = stored
        }
    }

    private var notesFoldersFile: URL? {
        if let notesFoldersFileURL { return notesFoldersFileURL }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return base.appendingPathComponent("Avedo", isDirectory: true).appendingPathComponent("notes-folders.json")
    }

    private var notesFoldersPersisting: Bool {
        notesStore != nil || notesFoldersFileURL != nil
    }

    public func loadNotesFolders() {
        guard !notesFoldersLoaded else { return }
        notesFoldersLoaded = true
        guard notesFoldersPersisting, let file = notesFoldersFile else { return }
        notesFolderMap = NotesFolderMap.load(from: file)
    }

    func saveNotesFolders() {
        guard notesFoldersPersisting, let file = notesFoldersFile else { return }
        notesFolderMap.save(to: file)
    }

    nonisolated static func writeNotesIndexSnapshot(_ entries: [String: NotesIndexEntry], to file: URL) {
        try? FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: file, options: .atomic)
        }
    }

    func saveNotesIndex() {
        guard notesIndexPersisting, let file = notesIndexFile else { return }
        NotesIndexWriter.shared.schedule(notesIndexEntries, to: file)
    }

    public func flushNotesIndex() {
        guard notesIndexPersisting, let file = notesIndexFile else { return }
        NotesIndexWriter.shared.flush(notesIndexEntries, to: file)
    }

    public func loadNotes(force: Bool = false) {
        guard place.section == .notes else { return }
        loadNotesIndexIfNeeded()
        guard let notesStore else {
            stopNotesIndexing()
            notesLink = .notConnected
            notesLoading = false
            notesNoteNotice = "Заметки не подключены."
            return
        }
        if !force, notesLoading { return }
        if !force, case .connected = notesLink, let at = notesLoadedAt,
           Date().timeIntervalSince(at) < 60 {
            return
        }
        stopNotesIndexing()
        notesLoadToken += 1
        let token = notesLoadToken
        notesLoading = true
        if !force, case .notConnected = notesLink, let cached = readNotesCache() {
            setNotesPicture(
                NotesPicture(folders: cached.folders, notes: cached.notes, foldersLoaded: true),
                loadedAt: Date(timeIntervalSince1970: cached.loadedAt),
                persistCache: false
            )
            DeskPerf.mark("notes.cache.hydrated notes=\(cached.notes.count)")
        }
        DeskPerf.mark("notes.load.begin")
        notesStore.load { [weak self] picture in
            guard let self, self.notesLoadToken == token else { return }
            self.notesLoading = false
            guard self.place.section == .notes else { return }
            DeskPerf.mark("notes.load.end notes=\(picture?.notes.count ?? -1)")
            if let picture {
                self.setNotesPicture(picture, loadedAt: Date())
                self.notesNoteNotice = nil
                self.startNotesIndexing()
            } else {
                self.notesLink = .notConnected
                self.notesLoadedAt = nil
                self.notesNoteNotice = "Не удалось прочитать заметки. Разрешите Avedo доступ к «Заметкам» в Автоматизации."
                self.removeNotesCache()
            }
        }
    }

    public func openNote(_ id: String) {
        guard place.section == .notes, !id.isEmpty else { return }
        loadNotesIndexIfNeeded()
        notesNoteNotice = nil
        notesSelectedID = id
        notesReadToken += 1
        let token = notesReadToken
        let summary = notesSummary(id)
        if let entry = notesIndexEntries[id] {
            if summary == nil || abs(summary!.modified - entry.modified) < 0.001 {
                notesNoteLoading = false
                notesNote = DeskNoteBody(
                    id: id,
                    title: entry.title,
                    plaintext: entry.body,
                    html: nil,
                    attachments: entry.attachments ?? 0,
                    summary: summary ?? entry.summary
                )
                return
            }
        }
        guard let notesStore else {
            notesNote = nil
            notesNoteLoading = false
            notesNoteNotice = "Заметки не подключены."
            return
        }
        notesNoteLoading = true
        notesNote = nil
        notesStore.read(id: id) { [weak self] body in
            guard let self, self.notesReadToken == token else { return }
            self.notesNoteLoading = false
            guard self.place.section == .notes else { return }
            guard let body else {
                self.notesNoteNotice = "Не удалось прочитать заметку — попробуйте ещё раз."
                return
            }
            self.notesNoteNotice = nil
            self.notesNote = body
            self.recordNoteBody(body)
        }
    }

    @discardableResult
    public func createNote(title: String, body: String, folderID: String? = nil) -> DeskNoteSummary? {
        guard place.section == .notes else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            notesNoteNotice = "Впишите заголовок заметки."
            return nil
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            return nil
        }
        loadNotesIndexIfNeeded()
        let html = NotesHTML.html(fromPlain: body)
        notesNoteNotice = nil
        var created: DeskNoteSummary?
        notesStore.create(title: trimmed, html: html, folderID: folderID) { [weak self] summary in
            guard let self else { return }
            guard let summary else {
                self.notesNoteNotice = "Не удалось создать заметку — попробуйте ещё раз."
                return
            }
            self.notesNoteNotice = nil
            created = summary
            self.applyCreatedNote(summary, title: trimmed, body: body, html: html)
        }
        return created
    }

    private func applyCreatedNote(_ summary: DeskNoteSummary, title: String, body: String, html: String) {
        notesNoteNotice = nil
        mergeNoteSummary(summary)
        let note = DeskNoteBody(
            id: summary.id,
            title: summary.title.isEmpty ? title : summary.title,
            plaintext: body,
            html: html,
            attachments: 0,
            summary: summary
        )
        recordNoteBody(note)
        notesSelectedID = summary.id
        notesNoteLoading = false
        notesNote = note
    }

    /// Правило правки заметки по уже известным данным: тело (с HTML), запись
    /// индекса и список. Неизвестный HTML — осторожный отказ от правки.
    public func noteEditSafety(for id: String) -> NoteEditSafety {
        loadNotesIndexIfNeeded()
        let body = notesNote?.id == id ? notesNote : nil
        return NoteEditSafety.inspect(
            body: body,
            entry: notesIndexEntries[id],
            summary: notesSummary(id)
        )
    }

    /// Читает заметку из «Заметок», чтобы узнать её HTML перед правкой.
    /// `completion(nil)` — прочитать не удалось, `notesNoteNotice` уже выставлен.
    public func prepareNoteForEditing(
        _ id: String,
        completion: @escaping @MainActor (DeskNoteBody?) -> Void
    ) {
        guard place.section == .notes, !id.isEmpty else {
            completion(nil)
            return
        }
        loadNotesIndexIfNeeded()
        if let note = notesNote, note.id == id, note.html != nil {
            completion(note)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion(nil)
            return
        }
        notesNoteNotice = nil
        notesNoteLoading = true
        notesReadToken += 1
        let token = notesReadToken
        notesStore.read(id: id) { [weak self] body in
            guard let self, self.notesReadToken == token else { return }
            self.notesNoteLoading = false
            guard self.place.section == .notes else {
                completion(nil)
                return
            }
            guard let body else {
                self.notesNoteNotice = "Не удалось прочитать заметку — попробуйте ещё раз."
                completion(nil)
                return
            }
            self.notesNoteNotice = nil
            self.notesNote = body
            self.recordNoteBody(body)
            completion(body)
        }
    }

    public func updateNote(
        id: String,
        title: String,
        body: String? = nil,
        changed: Bool = false,
        completion: ((Bool) -> Void)? = nil,
        undoKey: String? = nil
    ) {
        guard place.section == .notes, !id.isEmpty else {
            completion?(false)
            return
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            notesNoteNotice = "Впишите заголовок заметки."
            completion?(false)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(false)
            return
        }
        loadNotesIndexIfNeeded()
        let existing = notesSummary(id)
        let existingNote = notesNote?.id == id ? notesNote : nil
        let safety = NoteEditSafety.inspect(
            body: existingNote,
            entry: notesIndexEntries[id],
            summary: existing
        )
        guard safety.canEdit else {
            notesNoteNotice = safety.refusalText
            completion?(false)
            return
        }
        let currentPlain: String? = existingNote?.plaintext ?? notesIndexEntries[id]?.body
        let bodyDiffers: Bool
        if let body {
            bodyDiffers = changed || currentPlain == nil || body != currentPlain!
        } else {
            bodyDiffers = false
        }
        let html: String? = bodyDiffers
            ? NotesHTML.html(fromPlain: body ?? currentPlain ?? "")
            : nil
        let finalPlain = body ?? currentPlain ?? ""
        notesNoteNotice = nil
        notesNoteLoading = true
        notesReadToken += 1
        let token = notesReadToken
        notesStore.update(id: id, title: trimmed, html: html) { [weak self] summary in
            guard let self else { return }
            let fresh = self.notesReadToken == token
            if fresh { self.notesNoteLoading = false }
            guard self.place.section == .notes else {
                completion?(false)
                return
            }
            guard let summary else {
                if fresh {
                    self.notesNoteNotice = "Не удалось изменить заметку — попробуйте ещё раз."
                }
                completion?(false)
                return
            }
            if fresh { self.notesNoteNotice = nil }
            var merged = summary
            if merged.id.isEmpty { merged.id = id }
            if merged.title.isEmpty { merged.title = trimmed }
            if let existing {
                if merged.folderID.isEmpty {
                    merged.folderID = existing.folderID
                    merged.account = existing.account
                    merged.folderName = existing.folderName
                }
                if merged.created == 0 { merged.created = existing.created }
                if existing.protected { merged.protected = true }
            }
            if merged.modified == 0 {
                merged.modified = Date().timeIntervalSince1970
            }
            self.mergeNoteSummary(merged)
            self.applyNoteSummary(
                merged,
                plaintext: bodyDiffers ? finalPlain : nil,
                attachments: bodyDiffers ? (existingNote?.attachments ?? self.notesIndexEntries[id]?.attachments) : nil
            )
            if let note = existingNote {
                self.notesNote = DeskNoteBody(
                    id: id,
                    title: merged.title,
                    plaintext: finalPlain,
                    html: html ?? note.html,
                    attachments: note.attachments,
                    summary: merged,
                    attachmentItems: note.attachmentItems
                )
            }
            completion?(true)
        }
    }

    public func deleteNote(id: String, completion: ((Bool) -> Void)? = nil) {
        guard place.section == .notes, !id.isEmpty else {
            completion?(false)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(false)
            return
        }
        loadNotesIndexIfNeeded()
        notesNoteNotice = nil
        notesNoteLoading = true
        notesReadToken += 1
        let token = notesReadToken
        notesStore.delete(id: id) { [weak self] ok in
            guard let self else { return }
            let fresh = self.notesReadToken == token
            if fresh { self.notesNoteLoading = false }
            guard self.place.section == .notes else {
                completion?(false)
                return
            }
            guard ok else {
                if fresh {
                    self.notesNoteNotice = "Не удалось удалить заметку — попробуйте ещё раз."
                }
                completion?(false)
                return
            }
            self.notesNoteNotice = nil
            self.removeNoteFromState(id)
            completion?(true)
        }
    }

    public func moveNote(id: String, folderID: String, completion: ((Bool) -> Void)? = nil) {
        guard place.section == .notes, !id.isEmpty, !folderID.isEmpty else {
            completion?(false)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(false)
            return
        }
        loadNotesIndexIfNeeded()
        let targetFolder = notesFolders.first(where: { $0.id == folderID })
        let existing = notesSummary(id)
        notesNoteNotice = nil
        notesNoteLoading = true
        notesReadToken += 1
        let token = notesReadToken
        notesStore.move(id: id, folderID: folderID) { [weak self] summary in
            guard let self else { return }
            let fresh = self.notesReadToken == token
            if fresh { self.notesNoteLoading = false }
            guard self.place.section == .notes else {
                completion?(false)
                return
            }
            guard let summary else {
                if fresh {
                    self.notesNoteNotice = "Не удалось переместить заметку — попробуйте ещё раз."
                }
                completion?(false)
                return
            }
            self.notesNoteNotice = nil
            self.applyMovedNote(summary, id: id, targetFolder: targetFolder, existing: existing)
            completion?(true)
        }
    }

    private func applyMovedNote(
        _ summary: DeskNoteSummary,
        id: String,
        targetFolder: DeskNoteFolder?,
        existing: DeskNoteSummary?
    ) {
        var merged = summary
        if merged.id.isEmpty { merged.id = id }
        if merged.folderID.isEmpty, let targetFolder {
            merged.folderID = targetFolder.id
            merged.account = targetFolder.account
            merged.folderName = targetFolder.name
        }
        if merged.account.isEmpty, let targetFolder { merged.account = targetFolder.account }
        if merged.folderName.isEmpty, let targetFolder { merged.folderName = targetFolder.name }
        if let existing {
            if merged.title.isEmpty { merged.title = existing.title }
            if merged.created == 0 { merged.created = existing.created }
            if merged.modified == 0 { merged.modified = existing.modified }
            if existing.protected { merged.protected = true }
        }
        mergeNoteSummary(merged)
        applyNoteSummary(merged)
        if let note = notesNote, note.id == id {
            notesNote = DeskNoteBody(
                id: note.id,
                title: merged.title.isEmpty ? note.title : merged.title,
                plaintext: note.plaintext,
                html: note.html,
                attachments: note.attachments,
                summary: merged,
                attachmentItems: note.attachmentItems
            )
        }
    }

    @discardableResult
    public func createNoteFolder(
        name: String,
        account: String? = nil,
        completion: ((DeskNoteFolder?) -> Void)? = nil
    ) -> DeskNoteFolder? {
        guard place.section == .notes else {
            completion?(nil)
            return nil
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            notesNoteNotice = "Впишите название папки."
            completion?(nil)
            return nil
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(nil)
            return nil
        }
        let normalizedAccount = account?.trimmingCharacters(in: .whitespacesAndNewlines)
        notesNoteNotice = nil
        var created: DeskNoteFolder?
        notesStore.createFolder(name: trimmed, account: normalizedAccount) { [weak self] folder in
            guard let self else { return }
            guard self.place.section == .notes else {
                completion?(nil)
                return
            }
            guard let folder else {
                self.notesNoteNotice = "Не удалось создать папку — попробуйте ещё раз."
                completion?(nil)
                return
            }
            self.notesNoteNotice = nil
            self.addNoteFolder(folder)
            created = folder
            completion?(folder)
        }
        return created
    }

    public func showNoteInApp(_ id: String) {
        guard place.section == .notes, !id.isEmpty else { return }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            return
        }
        notesStore.show(id: id) { [weak self] ok in
            guard let self else { return }
            self.notesNoteNotice = ok ? nil : "Не удалось открыть заметку в «Заметках»."
        }
    }

    // MARK: - Копирование текста и текстовые копии

    /// Простой текст заметки для буфера обмена: только тело без вложений и
    /// разметки. Берёт загруженное тело или запись индекса; если тела нет —
    /// возвращает `nil`, ничего не придумывая. Защищённая и пустая заметка
    /// тоже дают `nil`.
    public func notePlainTextForCopy(_ id: String) -> String? {
        guard !id.isEmpty else { return nil }
        loadNotesIndexIfNeeded()
        if notesSummary(id)?.protected == true || notesIndexEntries[id]?.protected == true {
            return nil
        }
        let text: String?
        if let body = notesNote, body.id == id {
            if body.summary?.protected == true { return nil }
            text = body.plaintext
        } else if let entry = notesIndexEntries[id], entry.bodyDate != nil || !entry.body.isEmpty {
            text = entry.body
        } else {
            text = nil
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    /// Копирует простой текст заметки: возвращает его для записи в буфер
    /// обмена или выставляет понятный `notesNoteNotice` без утечки тела.
    @discardableResult
    public func copyNoteText(_ id: String) -> String? {
        guard place.section == .notes, !id.isEmpty else { return nil }
        if let text = notePlainTextForCopy(id) {
            notesNoteNotice = nil
            return text
        }
        notesNoteNotice = noteCopyRefusalText(id)
        return nil
    }

    private func noteCopyRefusalText(_ id: String) -> String {
        let protected = notesSummary(id)?.protected == true
            || notesIndexEntries[id]?.protected == true
            || (notesNote?.id == id && notesNote?.summary?.protected == true)
        if protected {
            return "Защищённую паролем заметку скопировать нельзя."
        }
        if let body = notesNote, body.id == id {
            return "Заметка пустая — копировать нечего."
        }
        if let entry = notesIndexEntries[id], entry.bodyDate != nil || !entry.body.isEmpty {
            return "Заметка пустая — копировать нечего."
        }
        if notesSummary(id) == nil {
            return "Заметка не найдена"
        }
        return "Текст заметки ещё не загружен — откройте её."
    }

    /// Можно ли создать текстовую копию: только для заметки только для чтения
    /// с вложениями или форматированием, не защищённой паролем и с текстом.
    public func canCreateTextCopy(of id: String) -> Bool {
        guard !id.isEmpty else { return false }
        loadNotesIndexIfNeeded()
        guard case .protected = noteEditSafety(for: id) else { return false }
        return notePlainTextForCopy(id) != nil
    }

    /// Создаёт в «Заметках» обычную заметку с простым текстом исходной в той
    /// же папке. Исходная заметка не меняется; после успеха выбирается копия.
    @discardableResult
    public func createTextCopy(
        of id: String,
        completion: ((DeskNoteSummary?) -> Void)? = nil
    ) -> DeskNoteSummary? {
        guard place.section == .notes, !id.isEmpty else {
            completion?(nil)
            return nil
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(nil)
            return nil
        }
        loadNotesIndexIfNeeded()
        let summary = notesSummary(id)
        let safety = noteEditSafety(for: id)
        if safety == .locked {
            notesNoteNotice = "Защищённую паролем заметку скопировать нельзя."
            completion?(nil)
            return nil
        }
        if summary == nil && notesNote?.id != id && notesIndexEntries[id] == nil {
            notesNoteNotice = "Заметка не найдена"
            completion?(nil)
            return nil
        }
        guard case .protected = safety else {
            if safety == .unknown, let refusal = safety.refusalText {
                notesNoteNotice = refusal
            } else {
                notesNoteNotice = "Текстовая копия доступна только для заметки с вложениями или форматированием."
            }
            completion?(nil)
            return nil
        }
        guard let text = notePlainTextForCopy(id) else {
            notesNoteNotice = noteCopyRefusalText(id)
            completion?(nil)
            return nil
        }
        if notesTextCopyPendingID == id {
            completion?(nil)
            return nil
        }
        let title = Self.textCopyTitle(summary?.title ?? notesNote?.title ?? notesIndexEntries[id]?.title ?? "")
        let html = NotesHTML.html(fromPlain: text)
        let rawFolderID = summary?.folderID ?? notesNote?.summary?.folderID ?? notesIndexEntries[id]?.folderID
        let folderID = (rawFolderID?.isEmpty == false) ? rawFolderID : nil
        notesNoteNotice = nil
        notesTextCopyPendingID = id
        var created: DeskNoteSummary?
        notesStore.create(title: title, html: html, folderID: folderID) { [weak self] copy in
            guard let self else { return }
            self.notesTextCopyPendingID = nil
            guard self.place.section == .notes else {
                completion?(nil)
                return
            }
            guard let copy else {
                self.notesNoteNotice = "Не удалось создать копию заметки — попробуйте ещё раз."
                completion?(nil)
                return
            }
            self.applyCreatedNote(copy, title: title, body: text, html: html)
            self.notesNoteNotice = "Создана текстовая копия заметки."
            created = copy
            completion?(copy)
        }
        return created
    }

    /// Заголовок текстовой копии: непустой, разумно обрезанный плюс « — копия».
    public static func textCopyTitle(_ raw: String) -> String {
        var base = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.isEmpty { base = "Без названия" }
        if base.count > 120 {
            base = String(base.prefix(120)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if base.isEmpty { base = "Без названия" }
        return "\(base) — копия"
    }

    public func searchNotes(query: String, folderID: String? = nil) -> [DeskNoteSummary] {
        loadNotesIndexIfNeeded()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var byID: [String: DeskNoteSummary] = [:]
        for note in notesPicture?.notes ?? [] {
            if let folderID, note.folderID != folderID { continue }
            byID[note.id] = note
        }
        for entry in notesIndexEntries.values {
            if let folderID, entry.folderID != folderID { continue }
            if byID[entry.id] == nil {
                byID[entry.id] = entry.summary
            }
        }
        let found = byID.values.filter { note in
            if needle.isEmpty { return true }
            if note.title.lowercased().contains(needle) { return true }
            if note.folderName.lowercased().contains(needle) { return true }
            if let body = notesIndexEntries[note.id]?.body, body.lowercased().contains(needle) {
                return true
            }
            return false
        }
        return found.sorted { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            let left = lhs.title.lowercased()
            let right = rhs.title.lowercased()
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
    }

    private func notesSummary(_ id: String) -> DeskNoteSummary? {
        if let note = notesPicture?.notes.first(where: { $0.id == id }) { return note }
        return notesIndexEntries[id]?.summary
    }

    private func applyNoteSummary(
        _ summary: DeskNoteSummary,
        plaintext: String? = nil,
        attachments: Int? = nil
    ) {
        var entry = notesIndexEntries[summary.id]
        if entry == nil {
            guard plaintext != nil else { return }
            entry = NotesIndexEntry(
                id: summary.id,
                folderID: summary.folderID,
                account: summary.account,
                folderName: summary.folderName,
                title: summary.title,
                created: summary.created,
                modified: summary.modified,
                protected: summary.protected,
                body: "",
                bodyDate: nil,
                attachments: attachments ?? 0
            )
        }
        guard var updated = entry else { return }
        if !summary.folderID.isEmpty { updated.folderID = summary.folderID }
        if !summary.account.isEmpty { updated.account = summary.account }
        if !summary.folderName.isEmpty { updated.folderName = summary.folderName }
        updated.title = summary.title
        if summary.created != 0 { updated.created = summary.created }
        updated.modified = summary.modified
        updated.protected = summary.protected
        if let plaintext {
            updated.body = plaintext.utf8.count <= NotesIndex.bodyLimit
                ? plaintext
                : String(plaintext.prefix(NotesIndex.bodyLimit))
            updated.bodyDate = Date().timeIntervalSince1970
        }
        if let attachments { updated.attachments = attachments }
        notesIndexEntries[summary.id] = updated
        let trimmed = NotesIndex.trimmed(notesIndexEntries)
        if trimmed.count != notesIndexEntries.count {
            notesIndexEntries = trimmed
        }
        saveNotesIndex()
    }

    private func removeNoteFromState(_ id: String) {
        if case .connected(var picture) = notesLink {
            picture.notes.removeAll { $0.id == id }
            setNotesPicture(picture)
        }
        if notesIndexEntries.removeValue(forKey: id) != nil {
            saveNotesIndex()
        }
        if notesNote?.id == id {
            notesNote = nil
        }
        if notesSelectedID == id {
            notesSelectedID = nil
        }
    }

    private func addNoteFolder(_ folder: DeskNoteFolder) {
        guard case .connected(var picture) = notesLink else { return }
        if let index = picture.folders.firstIndex(where: { $0.id == folder.id }) {
            picture.folders[index] = folder
        } else {
            picture.folders.append(folder)
        }
        picture.folders.sort {
            if $0.account != $1.account { return $0.account < $1.account }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }
        setNotesPicture(picture)
    }

    private func mergeNoteSummary(_ summary: DeskNoteSummary) {
        guard case .connected(var picture) = notesLink else { return }
        if let index = picture.notes.firstIndex(where: { $0.id == summary.id }) {
            picture.notes[index] = summary
        } else {
            picture.notes.append(summary)
        }
        picture.notes.sort { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            return lhs.id < rhs.id
        }
        setNotesPicture(picture)
    }

    func recordNoteBody(_ note: DeskNoteBody, persist: Bool = true) {
        let summary = note.summary ?? notesSummary(note.id) ?? DeskNoteSummary(
            id: note.id,
            folderID: "",
            account: "",
            folderName: "",
            title: note.title,
            created: 0,
            modified: 0,
            protected: false
        )
        let text = note.plaintext.utf8.count <= NotesIndex.bodyLimit
            ? note.plaintext
            : String(note.plaintext.prefix(NotesIndex.bodyLimit))
        let entry = NotesIndexEntry(
            id: note.id,
            folderID: summary.folderID,
            account: summary.account,
            folderName: summary.folderName,
            title: summary.title.isEmpty ? note.title : summary.title,
            created: summary.created,
            modified: summary.modified,
            protected: summary.protected,
            body: text,
            bodyDate: Date().timeIntervalSince1970,
            attachments: note.attachments
        )
        if notesIndexEntries[note.id] == entry { return }
        notesIndexEntries[note.id] = entry
        let trimmed = NotesIndex.trimmed(notesIndexEntries)
        if trimmed.count != notesIndexEntries.count {
            notesIndexEntries = trimmed
        }
        if persist {
            saveNotesIndex()
        }
    }

    // MARK: - Фоновая индексация тел заметок

    public func startNotesIndexing(force: Bool = false) {
        guard place.section == .notes,
              let notesStore,
              let picture = notesPicture else { return }
        if notesIndexRunning && !force { return }
        if force {
            notesIndexTask?.cancel()
            notesIndexTask = nil
        }
        notesIndexGeneration += 1
        let generation = notesIndexGeneration

        var folders: [DeskNoteFolder] = []
        var seenFolders = Set<String>()
        for folder in picture.folders where seenFolders.insert(folder.id).inserted {
            guard !folder.id.isEmpty, !folder.id.hasPrefix("__account__") else { continue }
            folders.append(folder)
        }
        var notesByFolder: [String: [DeskNoteSummary]] = [:]
        var seenNotes = Set<String>()
        for note in picture.notes where seenNotes.insert(note.id).inserted {
            guard !note.folderID.isEmpty else { continue }
            notesByFolder[note.folderID, default: []].append(note)
        }
        let work: [(folder: DeskNoteFolder, notes: [DeskNoteSummary])] = folders.compactMap { folder in
            guard let notes = notesByFolder[folder.id], !notes.isEmpty else { return nil }
            let needsWork = notes.contains { !isNotesIndexFresh(notesIndexEntries[$0.id], summary: $0) }
            return needsWork ? (folder: folder, notes: notes) : nil
        }
        guard !work.isEmpty else {
            notesIndexRunning = false
            notesIndexNotice = nil
            return
        }
        var totalIDs = Set<String>()
        for item in work {
            for note in item.notes { totalIDs.insert(note.id) }
        }
        notesIndexDone = 0
        notesIndexTotal = totalIDs.count
        notesIndexRunning = true
        notesIndexNotice = nil
        let limit = max(1, notesIndexBatchLimit)
        notesIndexTask = Task { [weak self] in
            guard let self else { return }
            await self.runNotesIndexing(
                generation: generation,
                store: notesStore,
                work: work,
                limit: limit
            )
        }
    }

    public func stopNotesIndexing() {
        notesIndexTask?.cancel()
        notesIndexTask = nil
        notesIndexGeneration += 1
        notesIndexRunning = false
        notesIndexTotal = 0
        notesIndexDone = 0
        notesIndexNotice = nil
    }

    private func runNotesIndexing(
        generation: Int,
        store: any NotesStoring,
        work: [(folder: DeskNoteFolder, notes: [DeskNoteSummary])],
        limit: Int
    ) async {
        var done = 0
        var seen = Set<String>()
        var failed = false
        func stale() -> Bool {
            Task.isCancelled || notesIndexGeneration != generation
        }
        outer: for item in work {
            let folder = item.folder
            var summaryByID: [String: DeskNoteSummary] = [:]
            for note in item.notes { summaryByID[note.id] = note }
            var offset = 0
            var folderTotal = 0
            var calls = 0
            while true {
                if stale() { return }
                let batch = await fetchNotesIndexBatch(
                    store: store,
                    folderID: folder.id,
                    offset: offset,
                    limit: limit
                )
                if stale() { return }
                guard let batch else {
                    failed = true
                    break outer
                }
                folderTotal = max(batch.total, offset + batch.notes.count)
                if batch.notes.isEmpty { break }
                let now = Date().timeIntervalSince1970
                var updates: [String: NotesIndexEntry] = [:]
                var batchDone = 0
                for note in batch.notes {
                    guard seen.insert(note.id).inserted else { continue }
                    batchDone += 1
                    let existing = updates[note.id] ?? notesIndexEntries[note.id]
                    if isNotesIndexFresh(existing, note: note) { continue }
                    updates[note.id] = makeNotesIndexEntry(
                        note,
                        folder: folder,
                        summary: summaryByID[note.id],
                        existing: existing,
                        now: now
                    )
                }
                if !updates.isEmpty {
                    var merged = notesIndexEntries
                    for (id, entry) in updates { merged[id] = entry }
                    notesIndexEntries = NotesIndex.trimmed(merged)
                    saveNotesIndex()
                }
                done += batchDone
                notesIndexTotal = max(notesIndexTotal, done)
                notesIndexDone = done
                offset += batch.notes.count
                calls += 1
                if offset >= folderTotal || calls > 10_000 { break }
            }
        }
        if stale() { return }
        notesIndexTask = nil
        notesIndexRunning = false
        if failed {
            notesIndexNotice = "Не удалось проиндексировать заметки — попробуйте ещё раз."
            return
        }
        notesIndexDone = notesIndexTotal
        notesIndexNotice = nil
    }

    private func fetchNotesIndexBatch(
        store: any NotesStoring,
        folderID: String,
        offset: Int,
        limit: Int
    ) async -> NotesIndexedBatch? {
        let box = NotesIndexResumeBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<NotesIndexedBatch?, Never>) in
                box.install(continuation)
                store.indexNotes(folderID: folderID, offset: offset, limit: limit) { batch in
                    box.finish(batch)
                }
            }
        } onCancel: {
            box.finish(nil)
        }
    }

    private func isNotesIndexFresh(_ entry: NotesIndexEntry?, summary: DeskNoteSummary) -> Bool {
        guard let entry else { return false }
        guard abs(entry.modified - summary.modified) < 0.001 else { return false }
        if summary.protected || entry.protected {
            return entry.protected == summary.protected
        }
        return !entry.body.isEmpty || entry.bodyDate != nil
    }

    private func isNotesIndexFresh(_ entry: NotesIndexEntry?, note: NotesIndexedNote) -> Bool {
        guard let entry else { return false }
        guard abs(entry.modified - note.modified) < 0.001 else { return false }
        if note.protected || entry.protected {
            return entry.protected == note.protected
        }
        return !entry.body.isEmpty || entry.bodyDate != nil
    }

    private func makeNotesIndexEntry(
        _ note: NotesIndexedNote,
        folder: DeskNoteFolder,
        summary: DeskNoteSummary?,
        existing: NotesIndexEntry?,
        now: Double
    ) -> NotesIndexEntry {
        let protected = note.protected
        let body: String
        if protected {
            body = ""
        } else if note.body.count > NotesIndex.bodyLimit {
            body = String(note.body.prefix(NotesIndex.bodyLimit))
        } else {
            body = note.body
        }
        let folderID = nonEmpty(summary?.folderID) ?? folder.id
        let account = nonEmpty(folder.account) ?? nonEmpty(summary?.account) ?? existing?.account ?? ""
        let folderName = nonEmpty(folder.name) ?? nonEmpty(summary?.folderName) ?? existing?.folderName ?? ""
        let title: String
        if !note.title.isEmpty {
            title = note.title
        } else if let summaryTitle = nonEmpty(summary?.title) {
            title = summaryTitle
        } else {
            title = existing?.title ?? ""
        }
        let created: Double
        if let value = summary?.created, value != 0 {
            created = value
        } else {
            created = existing?.created ?? 0
        }
        let modified: Double
        if note.modified != 0 {
            modified = note.modified
        } else if let value = summary?.modified, value != 0 {
            modified = value
        } else {
            modified = existing?.modified ?? 0
        }
        return NotesIndexEntry(
            id: note.id,
            folderID: folderID,
            account: account,
            folderName: folderName,
            title: title,
            created: created,
            modified: modified,
            protected: protected,
            body: body,
            bodyDate: protected ? nil : now,
            attachments: existing?.attachments
        )
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    // MARK: - Wiki-папки сущностей

    public var notesWikiTree: [NotesWikiNode] {
        notesWikiSnapshot.roots
    }

    public var notesWikiSnapshot: NotesWikiSnapshot {
        let key = NotesWikiCacheKey(
            treeVersion: treeVersion,
            companiesVersion: companiesVersion,
            contractsVersion: contractsVersion,
            notesLink: notesLink,
            folderMap: notesFolderMap
        )
        if let cache = notesWikiCache, cache.key == key {
            return cache.snapshot
        }
        let snapshot = NotesWiki.buildSnapshot(
            companies: companies,
            contracts: contracts,
            tree: tree,
            picture: notesPicture,
            map: notesFolderMap
        )
        notesWikiCache = NotesWikiCacheEntry(key: key, snapshot: snapshot)
        notesWikiBuilds += 1
        return snapshot
    }

    public func wikiNode(for id: String) -> NotesWikiNode? {
        notesWikiSnapshot.nodes[id]
    }

    public func notes(in node: NotesWikiNode) -> [DeskNoteSummary] {
        let snapshot = notesWikiSnapshot
        guard let picture = notesPicture else { return [] }
        let unique = Self.uniqueNoteSummaries(picture.notes)
        return Self.sortedNotes(notes(in: node.id, snapshot: snapshot, unique: unique, folders: picture.folders))
    }

    public func notesCount(for node: NotesWikiNode) -> Int {
        (notesWikiSnapshot.nodes[node.id] ?? node).totalCount
    }

    /// Аккаунт Notes для корня «Avedo»: из маппинга, иначе iCloud (если есть), иначе первый.
    public var notesWikiAccount: String? {
        if let account = notesFolderMap.root?.account, !account.isEmpty {
            return account
        }
        let accounts = notesFolders.map(\.account).filter { !$0.isEmpty }
        if accounts.contains("iCloud") { return "iCloud" }
        return accounts.first
    }

    public func ensureFolder(for node: NotesWikiNode, completion: @escaping (String?) -> Void) {
        loadNotesIndexIfNeeded()
        let snapshot = notesWikiSnapshot
        let full = snapshot.nodes[node.id] ?? node
        guard let path = snapshot.folderPath(for: full), !path.isEmpty else {
            completion(nil)
            return
        }
        entityFolder(account: notesWikiAccount, path: path, completion: completion)
    }

    /// Обеспечивает цепочку папок Notes от корня до последнего сегмента пути.
    /// Существующие записи маппинга переиспользуются; при смене имени сущности
    /// папка переименовывается, удалённая папка пересоздаётся. При ошибке
    /// маппинг не меняется (кроме уже успешно созданных сегментов).
    public func entityFolder(
        account: String? = nil,
        path: [NotesWikiFolderStep],
        completion: @escaping (String?) -> Void
    ) {
        guard !path.isEmpty, notesStore != nil else {
            completion(nil)
            return
        }
        loadNotesIndexIfNeeded()
        if let leaf = path.last,
           let entityKind = leaf.entityKind, !entityKind.isEmpty,
           let entityID = leaf.entityID, !entityID.isEmpty,
           let entry = notesFolderMap.entry(entityKind: entityKind, entityID: entityID),
           !entry.folderID.isEmpty {
            let desiredName = NotesWiki.folderName(leaf.name, fallback: entityID)
            let deleted: Bool
            if let picture = notesPicture, picture.foldersLoaded {
                deleted = !picture.folders.contains(where: { $0.id == entry.folderID })
            } else {
                deleted = false
            }
            if !deleted {
                let actualName = notesPicture?.folders.first(where: { $0.id == entry.folderID })?.name ?? entry.name
                if entry.name == desiredName && actualName == desiredName {
                    completion(entry.folderID)
                    return
                }
                if let notesStore {
                    notesStore.renameFolder(id: entry.folderID, name: desiredName) { [weak self] folder in
                        guard let self, folder != nil else {
                            completion(nil)
                            return
                        }
                        self.updateFolderNameInPicture(id: entry.folderID, name: desiredName, account: entry.account)
                        if var updated = self.notesFolderMap.entries[entry.entityKey] {
                            updated.name = desiredName
                            if let folder, !folder.account.isEmpty { updated.account = folder.account }
                            self.notesFolderMap.upsert(updated)
                        }
                        self.saveNotesFolders()
                        completion(entry.folderID)
                    }
                    return
                }
            }
        }
        let resolvedAccount = account ?? notesWikiAccount
        ensureWikiRoot(account: resolvedAccount) { [weak self] root in
            guard let self, let root else {
                completion(nil)
                return
            }
            let rootAccount = root.account.isEmpty ? (resolvedAccount ?? "") : root.account
            self.ensureWikiSteps(
                path,
                index: 0,
                parentID: root.id,
                account: rootAccount,
                completion: completion
            )
        }
    }

    public func createNote(
        in entity: NotesWikiNode,
        title: String,
        body: String,
        completion: ((DeskNoteSummary?) -> Void)? = nil
    ) {
        guard place.section == .notes else {
            completion?(nil)
            return
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            notesNoteNotice = "Впишите заголовок заметки."
            completion?(nil)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(nil)
            return
        }
        loadNotesIndexIfNeeded()
        let html = NotesHTML.html(fromPlain: body)
        notesNoteNotice = nil
        let proceed: @MainActor (String?) -> Void = { [weak self] folderID in
            guard let self else {
                completion?(nil)
                return
            }
            guard let folderID, !folderID.isEmpty else {
                self.notesNoteNotice = "Не удалось подготовить папку для заметки — попробуйте ещё раз."
                completion?(nil)
                return
            }
            guard self.place.section == .notes else {
                completion?(nil)
                return
            }
            notesStore.create(title: trimmed, html: html, folderID: folderID) { [weak self] summary in
                guard let self else {
                    completion?(nil)
                    return
                }
                guard self.place.section == .notes else {
                    completion?(nil)
                    return
                }
                guard let summary else {
                    self.notesNoteNotice = "Не удалось создать заметку — попробуйте ещё раз."
                    completion?(nil)
                    return
                }
                self.applyCreatedNote(summary, title: trimmed, body: body, html: html)
                completion?(summary)
            }
        }
        if entity.kind.isEntity {
            let snapshot = notesWikiSnapshot
            let full = snapshot.nodes[entity.id] ?? entity
            guard let path = snapshot.folderPath(for: full), !path.isEmpty else {
                notesNoteNotice = "Не удалось подготовить папку для заметки — попробуйте ещё раз."
                completion?(nil)
                return
            }
            entityFolder(account: notesWikiAccount, path: path) { folderID in
                proceed(folderID)
            }
        } else if let folderID = entity.folderID, !folderID.isEmpty {
            proceed(folderID)
        } else {
            notesNoteNotice = "Выберите папку или сущность."
            completion?(nil)
        }
    }

    public func moveNote(id: String, to entity: NotesWikiNode, completion: ((Bool) -> Void)? = nil) {
        guard place.section == .notes, !id.isEmpty else {
            completion?(false)
            return
        }
        guard let notesStore else {
            notesNoteNotice = "Заметки не подключены."
            completion?(false)
            return
        }
        if !entity.kind.isEntity {
            if let folderID = entity.folderID, !folderID.isEmpty {
                moveNote(id: id, folderID: folderID, completion: completion)
            } else {
                notesNoteNotice = "Выберите папку или сущность."
                completion?(false)
            }
            return
        }
        loadNotesIndexIfNeeded()
        let existing = notesSummary(id)
        notesNoteNotice = nil
        let snapshot = notesWikiSnapshot
        let full = snapshot.nodes[entity.id] ?? entity
        guard let path = snapshot.folderPath(for: full), !path.isEmpty else {
            notesNoteNotice = "Не удалось подготовить папку для заметки — попробуйте ещё раз."
            completion?(false)
            return
        }
        entityFolder(account: notesWikiAccount, path: path) { [weak self] folderID in
            guard let self else {
                completion?(false)
                return
            }
            guard let folderID, !folderID.isEmpty else {
                if self.place.section == .notes {
                    self.notesNoteNotice = "Не удалось подготовить папку для заметки — попробуйте ещё раз."
                }
                completion?(false)
                return
            }
            guard self.place.section == .notes else {
                completion?(false)
                return
            }
            let targetFolder = self.notesFolders.first(where: { $0.id == folderID })
            self.notesNoteNotice = nil
            self.notesNoteLoading = true
            self.notesReadToken += 1
            let token = self.notesReadToken
            notesStore.move(id: id, folderID: folderID) { [weak self] summary in
                guard let self else {
                    completion?(false)
                    return
                }
                let fresh = self.notesReadToken == token
                if fresh { self.notesNoteLoading = false }
                guard self.place.section == .notes else {
                    completion?(false)
                    return
                }
                guard let summary else {
                    if fresh {
                        self.notesNoteNotice = "Не удалось переместить заметку — попробуйте ещё раз."
                    }
                    completion?(false)
                    return
                }
                self.notesNoteNotice = nil
                self.applyMovedNote(summary, id: id, targetFolder: targetFolder, existing: existing)
                completion?(true)
            }
        }
    }

    // MARK: - Внутренние помощники wiki

    private func ensureWikiRoot(account: String?, completion: @escaping (DeskNoteFolder?) -> Void) {
        guard let notesStore else {
            completion(nil)
            return
        }
        let rootName = NotesWiki.rootFolderName
        if let root = notesFolderMap.root, !root.folderID.isEmpty {
            let exists: Bool
            if let picture = notesPicture, picture.foldersLoaded {
                exists = picture.folders.contains(where: { $0.id == root.folderID })
            } else {
                exists = true
            }
            if exists {
                let name = root.name.isEmpty ? rootName : root.name
                completion(DeskNoteFolder(id: root.folderID, account: root.account, name: name, parentID: nil))
                return
            }
        }
        let wantedAccount = account ?? notesWikiAccount
        notesStore.ensureFolder(account: wantedAccount, parentID: "", name: rootName) { [weak self] folder in
            guard let self else {
                completion(nil)
                return
            }
            guard let folder, !folder.id.isEmpty else {
                completion(nil)
                return
            }
            let resolvedName = folder.name.isEmpty ? rootName : folder.name
            let accountName = folder.account.isEmpty ? (wantedAccount ?? "") : folder.account
            self.notesFolderMap.root = NotesFolderRoot(
                account: accountName,
                folderID: folder.id,
                name: resolvedName
            )
            self.addNoteFolder(DeskNoteFolder(id: folder.id, account: accountName, name: resolvedName, parentID: nil))
            self.saveNotesFolders()
            completion(DeskNoteFolder(id: folder.id, account: accountName, name: resolvedName, parentID: nil))
        }
    }

    private func ensureWikiSteps(
        _ path: [NotesWikiFolderStep],
        index: Int,
        parentID: String,
        account: String,
        completion: @escaping (String?) -> Void
    ) {
        guard index < path.count else {
            completion(parentID)
            return
        }
        guard let notesStore else {
            completion(nil)
            return
        }
        let step = path[index]
        let desiredName = NotesWiki.folderName(step.name, fallback: step.entityID ?? "")
        if let entityKind = step.entityKind, !entityKind.isEmpty,
           let entityID = step.entityID, !entityID.isEmpty {
            let key = NotesFolderMap.entityKey(entityKind: entityKind, entityID: entityID)
            if let entry = notesFolderMap.entries[key], !entry.folderID.isEmpty {
                let deleted: Bool
                if let picture = notesPicture, picture.foldersLoaded {
                    deleted = !picture.folders.contains(where: { $0.id == entry.folderID })
                } else {
                    deleted = false
                }
                if !deleted {
                    let pictureFolder = notesPicture?.folders.first(where: { $0.id == entry.folderID })
                    let actualName = pictureFolder?.name ?? entry.name
                    if entry.name == desiredName && actualName == desiredName {
                        let accountName = pictureFolder?.account ?? entry.account
                        ensureWikiSteps(
                            path,
                            index: index + 1,
                            parentID: entry.folderID,
                            account: accountName.isEmpty ? account : accountName,
                            completion: completion
                        )
                        return
                    }
                    notesStore.renameFolder(id: entry.folderID, name: desiredName) { [weak self] folder in
                        guard let self, let folder else {
                            completion(nil)
                            return
                        }
                        let accountName = folder.account.isEmpty ? entry.account : folder.account
                        self.updateFolderNameInPicture(id: entry.folderID, name: desiredName, account: accountName)
                        if var updated = self.notesFolderMap.entries[key] {
                            updated.name = desiredName
                            if !folder.account.isEmpty { updated.account = folder.account }
                            self.notesFolderMap.upsert(updated)
                        }
                        self.saveNotesFolders()
                        self.ensureWikiSteps(
                            path,
                            index: index + 1,
                            parentID: entry.folderID,
                            account: accountName.isEmpty ? account : accountName,
                            completion: completion
                        )
                    }
                    return
                }
            }
            ensureFolderAtStep(
                step,
                desiredName: desiredName,
                key: key,
                parentID: parentID,
                account: account,
                path: path,
                index: index,
                completion: completion
            )
            return
        }
        notesStore.ensureFolder(account: account, parentID: parentID, name: desiredName) { [weak self] folder in
            guard let self else {
                completion(nil)
                return
            }
            guard let folder, !folder.id.isEmpty else {
                completion(nil)
                return
            }
            let accountName = folder.account.isEmpty ? account : folder.account
            let resolvedName = folder.name.isEmpty ? desiredName : folder.name
            self.addNoteFolder(DeskNoteFolder(
                id: folder.id,
                account: accountName,
                name: resolvedName,
                parentID: parentID.isEmpty ? nil : parentID
            ))
            self.ensureWikiSteps(
                path,
                index: index + 1,
                parentID: folder.id,
                account: accountName,
                completion: completion
            )
        }
    }

    private func ensureFolderAtStep(
        _ step: NotesWikiFolderStep,
        desiredName: String,
        key: String,
        parentID: String,
        account: String,
        path: [NotesWikiFolderStep],
        index: Int,
        completion: @escaping (String?) -> Void
    ) {
        guard let notesStore else {
            completion(nil)
            return
        }
        let entityKind = step.entityKind ?? ""
        let entityID = step.entityID ?? ""
        notesStore.ensureFolder(account: account, parentID: parentID, name: desiredName) { [weak self] folder in
            guard let self else {
                completion(nil)
                return
            }
            guard let folder, !folder.id.isEmpty else {
                completion(nil)
                return
            }
            let accountName = folder.account.isEmpty ? account : folder.account
            let entry = NotesFolderEntry(
                entityKind: entityKind,
                entityID: entityID,
                folderID: folder.id,
                name: desiredName,
                account: accountName,
                parentEntityKey: step.parentEntityKey,
                parentID: parentID.isEmpty ? nil : parentID
            )
            self.notesFolderMap.upsert(entry)
            self.addNoteFolder(DeskNoteFolder(
                id: folder.id,
                account: accountName,
                name: desiredName,
                parentID: parentID.isEmpty ? nil : parentID
            ))
            self.saveNotesFolders()
            self.ensureWikiSteps(
                path,
                index: index + 1,
                parentID: folder.id,
                account: accountName,
                completion: completion
            )
        }
    }

    private func updateFolderNameInPicture(id: String, name: String, account: String) {
        guard case .connected(var picture) = notesLink else { return }
        guard let index = picture.folders.firstIndex(where: { $0.id == id }) else { return }
        picture.folders[index].name = name
        if !account.isEmpty { picture.folders[index].account = account }
        picture.folders.sort {
            if $0.account != $1.account { return $0.account < $1.account }
            if $0.name != $1.name { return $0.name < $1.name }
            return $0.id < $1.id
        }
        setNotesPicture(picture)
    }

    private func notes(
        in nodeID: String,
        snapshot: NotesWikiSnapshot,
        unique: [DeskNoteSummary],
        folders: [DeskNoteFolder]
    ) -> [DeskNoteSummary] {
        guard let node = snapshot.nodes[nodeID] else { return [] }
        switch node.kind {
        case .all:
            return unique
        case .unlinked:
            let ids = Set(snapshot.unlinkedNoteIDs)
            return unique.filter { ids.contains($0.id) }
        case .otherFolders:
            let ids = snapshot.otherFolderSubtreeIDs
            return unique.filter { ids.contains($0.folderID) }
        case .otherFolder:
            guard let folderID = node.folderID, !folderID.isEmpty else { return [] }
            let subtree = NotesWiki.folderSubtreeIDs(folderID, folders: folders)
            return unique.filter { subtree.contains($0.folderID) }
        default:
            if node.kind.isEntity {
                guard let folderID = node.folderID, !folderID.isEmpty else { return [] }
                let subtree = NotesWiki.folderSubtreeIDs(folderID, folders: folders)
                return unique.filter { subtree.contains($0.folderID) }
            }
            var byID: [String: DeskNoteSummary] = [:]
            for child in node.children {
                for summary in notes(in: child.id, snapshot: snapshot, unique: unique, folders: folders) {
                    byID[summary.id] = summary
                }
            }
            return Array(byID.values)
        }
    }

    private static func uniqueNoteSummaries(_ notes: [DeskNoteSummary]) -> [DeskNoteSummary] {
        var seen = Set<String>()
        var result: [DeskNoteSummary] = []
        result.reserveCapacity(notes.count)
        for note in notes where seen.insert(note.id).inserted {
            result.append(note)
        }
        return result
    }

    private static func sortedNotes(_ notes: [DeskNoteSummary]) -> [DeskNoteSummary] {
        notes.sorted { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            return lhs.id < rhs.id
        }
    }
}

private final class NotesIndexResumeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var finished = false
    private var continuation: CheckedContinuation<NotesIndexedBatch?, Never>?

    func install(_ continuation: CheckedContinuation<NotesIndexedBatch?, Never>) {
        lock.lock()
        let done = finished
        if !done { self.continuation = continuation }
        lock.unlock()
        if done { continuation.resume(returning: nil) }
    }

    func finish(_ batch: NotesIndexedBatch?) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        finished = true
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(returning: batch)
    }
}
