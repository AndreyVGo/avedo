import Foundation

extension AvedoModel {
    // MARK: - Привязка и отвязка

    @discardableResult
    public func bindNote(_ cardID: String, note: AvedoNoteBody) -> Bool {
        let title = trimmedNonEmpty(note.title) ?? trimmedNonEmpty(note.summary?.title ?? "") ?? ""
        return bindNote(cardID, noteID: note.id, title: title)
    }

    @discardableResult
    public func bindNote(_ cardID: String, summary: AvedoNoteSummary) -> Bool {
        bindNote(cardID, noteID: summary.id, title: summary.title)
    }

    @discardableResult
    public func bindNote(_ cardID: String, noteID: String, title: String = "") -> Bool {
        bindNoteLink(cardID, link: TaskNoteLink(noteID: noteID, title: title))
    }

    @discardableResult
    public func bindNoteLink(_ cardID: String, link: TaskNoteLink) -> Bool {
        guard let current = card(cardID) else { return false }
        let noteID = link.noteID
        guard !noteID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if current.notes.contains(where: { $0.noteID == noteID }) { return true }
        var clean = link
        clean.title = normalizedNoteTitle(link.title)
        if clean.title.isEmpty {
            loadNotesIndexIfNeeded()
            if let entry = notesIndexEntries[noteID] {
                clean.title = normalizedNoteTitle(entry.title)
            } else if let summary = notesPicture?.notes.first(where: { $0.id == noteID }) {
                clean.title = normalizedNoteTitle(summary.title)
            }
        }
        return updateCard(cardID) { $0.notes.append(clean) }
    }

    public func unbindNote(_ cardID: String, noteID: String) {
        updateCard(cardID) { $0.notes.removeAll { $0.noteID == noteID } }
    }

    // MARK: - Задача из заметки

    @discardableResult
    public func createTask(fromNote note: AvedoNoteBody) -> String? {
        let noteID = note.id
        guard !noteID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard let title = noteTaskTitle(note) else { return nil }
        let link = TaskNoteLink(noteID: noteID, title: title)
        let id = nextID(prefix: "local", taken: Set(cards.map(\.id)))
        cards.append(
            WorkCard(
                id: id,
                title: title,
                column: .new,
                quadrant: 4,
                notes: [link]
            )
        )
        query = ""
        show(layout: .board)
        open(id)
        taskNoteNotice = nil
        return id
    }

    private func noteTaskTitle(_ note: AvedoNoteBody) -> String? {
        if let title = trimmedNonEmpty(note.title) { return normalizedNoteTitle(title) }
        if let summary = note.summary.flatMap({ trimmedNonEmpty($0.title) }) {
            return normalizedNoteTitle(summary)
        }
        for line in note.plaintext.components(separatedBy: .newlines) {
            if let text = trimmedNonEmpty(line) { return normalizedNoteTitle(text) }
        }
        return nil
    }

    private func normalizedNoteTitle(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Связанные задачи и заметки

    public func linkedCards(for noteID: String) -> [WorkCard] {
        guard !noteID.isEmpty else { return [] }
        return cards.filter { card in
            card.notes.contains { $0.noteID == noteID }
        }
    }

    public func linkedCards(for link: TaskNoteLink) -> [WorkCard] {
        linkedCards(for: link.noteID)
    }

    public func linkedNoteIDs() -> Set<String> {
        var ids = Set<String>()
        for card in cards {
            for link in card.notes {
                ids.insert(link.noteID)
            }
        }
        return ids
    }

    public func isNoteLinked(noteID: String) -> Bool {
        guard !noteID.isEmpty else { return false }
        return linkedNoteIDs().contains(noteID)
    }

    public func isNoteLinked(_ link: TaskNoteLink) -> Bool {
        isNoteLinked(noteID: link.noteID)
    }

    // MARK: - Пикер заметок по локальному индексу

    /// Пикер «Добавить заметку»: только локальный `notes-index.json` и уже
    /// загруженный список раздела, без обращения к Notes.app.
    public func notesForPicker(query: String) -> [TaskNoteLink] {
        loadNotesIndexIfNeeded()
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var byID: [String: AvedoNoteSummary] = [:]
        for note in notesPicture?.notes ?? [] {
            guard !note.id.isEmpty else { continue }
            byID[note.id] = note
        }
        for entry in notesIndexEntries.values where byID[entry.id] == nil {
            guard !entry.id.isEmpty else { continue }
            byID[entry.id] = entry.summary
        }
        let filtered = byID.values.filter { note in
            if needle.isEmpty { return true }
            if note.title.lowercased().contains(needle) { return true }
            if note.folderName.lowercased().contains(needle) { return true }
            if let body = notesIndexEntries[note.id]?.body, body.lowercased().contains(needle) {
                return true
            }
            return false
        }
        let sorted = filtered.sorted { lhs, rhs in
            if lhs.modified != rhs.modified { return lhs.modified > rhs.modified }
            let left = lhs.title.lowercased()
            let right = rhs.title.lowercased()
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
        return sorted.map { TaskNoteLink(noteID: $0.id, title: $0.title) }
    }

    // MARK: - Открытие заметки из задачи

    /// Явное действие «Открыть заметку»: переключает раздел, при необходимости
    /// загружает список и открывает заметку. Связь при ошибке не удаляется.
    public func openNoteFromTask(_ link: TaskNoteLink) {
        notesOpenTask?.cancel()
        notesOpenTask = nil
        taskNoteNotice = nil
        let noteID = link.noteID
        guard !noteID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            taskNoteNotice = "Заметка не найдена"
            return
        }
        guard notesStore != nil else {
            taskNoteNotice = "Заметки не подключены"
            return
        }
        if place.section != .notes {
            show(section: .notes)
        } else {
            loadNotes()
        }
        loadNotesIndexIfNeeded()
        if notesKnown(noteID) {
            finishOpenNoteFromTask(noteID)
            return
        }
        guard notesLoading else {
            taskNoteNotice = "Заметка не найдена"
            return
        }
        notesOpenTask = Task { @MainActor [weak self] in
            let deadline = Date().addingTimeInterval(5)
            while !Task.isCancelled, let self, self.notesLoading, Date() < deadline {
                try? await Task.sleep(nanoseconds: 20_000_000)
            }
            guard !Task.isCancelled, let self else { return }
            self.notesOpenTask = nil
            guard self.place.section == .notes else { return }
            self.finishOpenNoteFromTask(noteID)
        }
    }

    private func notesKnown(_ id: String) -> Bool {
        if notesIndexEntries[id] != nil { return true }
        return notesPicture?.notes.contains { $0.id == id } ?? false
    }

    private func finishOpenNoteFromTask(_ noteID: String) {
        guard notesKnown(noteID) else {
            taskNoteNotice = "Заметка не найдена"
            return
        }
        taskNoteNotice = nil
        openNote(noteID)
    }
}
