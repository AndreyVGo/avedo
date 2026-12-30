import AppKit
import Combine
import AvedoCore
import SwiftUI

struct NotesView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var query = ""
    @AvedoState private var debouncedQuery = ""
    @AvedoState private var searchResults: [AvedoNoteSummary] = []
    @AvedoState private var selectedNodeID: String
    @AvedoState private var expanded: Set<String> = ["companiesGroup", "projectsGroup"]
    @AvedoState private var readerOpen = false
    @AvedoState private var activeSheet: NotesSheet?
    @AvedoState private var createTargetID: String?
    @AvedoState private var createSaving = false
    @AvedoState private var newTitle = ""
    @AvedoState private var newBody = ""
    @AvedoState private var editID: String?
    @AvedoState private var editTitle = ""
    @AvedoState private var editBody = ""
    @AvedoState private var editSaving = false
    @AvedoState private var editSavedTitle = ""
    @AvedoState private var editSavedBody = ""
    @AvedoState private var editPending: [String: NoteEditDraft] = [:]
    @AvedoState private var editToken = 0
    @AvedoState private var editError: String?
    @AvedoState private var editHasSaved = false
    @AvedoState private var editUndo: NoteEditDraft?
    @AvedoState private var editAutosave = AvedoAutosave(delay: .milliseconds(800))
    @AvedoState private var deleteID: String?
    @AvedoState private var showsDeleteConfirm = false
    @AvedoState private var moveNoteID: String?
    @AvedoState private var moveFolderID = ""
    @AvedoState private var newFolderName = ""
    @AvedoState private var newFolderAccount = ""
    @AvedoState private var folderSaving = false
    @AvedoState private var showsTaskPicker = false

    private enum NotesSheet: String, Identifiable {
        case create
        case move
        case folder
        var id: String { rawValue }
    }

    /// Последнее состояние полей редактора: нужно для сравнения
    /// с уже сохранённым и для отложенного повтора записи.
    private struct NoteEditDraft: Equatable {
        var title: String
        var body: String
    }

    private struct CreateTarget: Identifiable {
        let id: String
        let title: String
        let path: String
        let icon: String
        let entity: NotesWikiNode?
        let folderID: String?
        let nodeID: String?
    }

    @MainActor
    init(model: AvedoModel, initialNodeID: String = "all") {
        self.model = model
        _selectedNodeID = AvedoState(initialValue: initialNodeID)
        var initialExpanded: Set<String> = ["companiesGroup", "projectsGroup"]
        let snapshot = model.notesWikiSnapshot
        var current = snapshot.nodes[initialNodeID]
        var seen = Set<String>()
        while let item = current,
              let parentID = item.parentID,
              let parent = snapshot.nodes[parentID],
              seen.insert(parentID).inserted {
            initialExpanded.insert(parentID)
            current = parent
        }
        _expanded = AvedoState(initialValue: initialExpanded)
        let reading = model.notesSelectedID != nil && model.notesNote?.id == model.notesSelectedID
        _readerOpen = AvedoState(initialValue: reading)
    }

    var body: some View {
        Group {
            switch model.notesLink {
            case .notConnected:
                if model.notesLoading {
                    AvedoPlaceholder(title: "Читаю заметки…")
                        .accessibilityIdentifier("notes-loading")
                } else {
                    disconnected
                }
            case .connected(let picture):
                connected(picture)
            }
        }
        .onDisappear {
            stopInlineEditing()
            model.flushNotesIndex()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.flushNotesIndex()
        }
        .onChange(of: model.notesOpenReaderToken) { _ in
            if model.notesNote != nil || model.notesSelectedID != nil {
                stopInlineEditing()
                readerOpen = true
            }
        }
    }

    // MARK: - Доступ

    private var disconnected: some View {
        VStack(spacing: 12) {
            AvedoPlaceholder(
                title: model.notesHasStore ? "Заметки не прочитаны" : "Заметки не подключены",
                message: disconnectedHint
            )
            .accessibilityIdentifier("notes-disconnected")
            HStack(spacing: 8) {
                Button("Обновить") {
                    model.loadNotes(force: true)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("notes-refresh")
                Button("Открыть настройки доступа") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("notes-open-automation")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            model.loadNotes()
        }
    }

    private var disconnectedHint: String {
        if let notice = model.notesNoteNotice, model.notesHasStore {
            return deskLocalized("\(notice) Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Заметки.")
        }
        return deskLocalized("Заметки читаются через Apple Events. Разрешите Avedo доступ к «Заметкам»: Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Заметки.")
    }

    // MARK: - Подключённый раздел

    private func connected(_ picture: NotesPicture) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let notice = model.notesNoteNotice {
                noticeBanner(notice)
            }
            if picture.folders.isEmpty && picture.notes.isEmpty && model.notesIndexEntries.isEmpty {
                emptyState
            } else {
                notesToolbar
                Divider()
                HStack(spacing: 0) {
                    treePane
                        .frame(width: 248)
                    Divider()
                    listPane
                        .frame(width: 320)
                    Divider()
                    readerPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if model.notesIndexRunning {
                HStack(spacing: 8) {
                    ProgressView(value: Double(model.notesIndexDone), total: Double(max(model.notesIndexTotal, 1)))
                        .progressViewStyle(.linear)
                        .frame(width: 120)
                        .accessibilityHidden(true)
                    Text("Индексация заметок… \(model.notesIndexDone) из \(model.notesIndexTotal)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Индексация заметок, \(model.notesIndexDone) из \(model.notesIndexTotal)")
                .accessibilityIdentifier("notes-index-progress")
            }
            if let notice = model.notesIndexNotice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("notes-index-notice")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: query) {
            if query == debouncedQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            debouncedQuery = query
        }
        .task(id: debouncedQuery) {
            let text = debouncedQuery
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                searchResults = []
                return
            }
            searchResults = model.searchNotes(query: text, folderID: nil)
            let merged = await model.hybridSearchNotes(query: text, folderID: nil)
            guard !Task.isCancelled, debouncedQuery == text else { return }
            searchResults = merged
        }
        .onAppear {
            model.loadNotes()
            expandAncestors(of: selectedNodeID)
            if !readerOpen, let id = model.notesSelectedID, model.notesNote?.id == id {
                readerOpen = true
            }
        }
        .onChange(of: model.notesSelectedID) { value in
            if value == nil {
                stopInlineEditing()
                readerOpen = false
            } else {
                readerOpen = true
                if let editing = editID, editing != value {
                    stopInlineEditing()
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .create:
                createSheet
            case .move:
                moveSheet
            case .folder:
                newFolderSheet
            }
        }
        .confirmationDialog(
            "Удалить заметку?",
            isPresented: $showsDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let id = deleteID {
                    deleteID = nil
                    model.deleteNote(id: id) { ok in
                        if ok {
                            let list = model.notes(in: currentNode)
                            if let first = list.first {
                                openNote(first.id)
                            } else {
                                readerOpen = false
                            }
                        }
                    }
                }
            }
            Button("Отмена", role: .cancel) {
                deleteID = nil
            }
        } message: {
            Text(verbatim: deleteMessage)
        }
    }

    private func noticeBanner(_ notice: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle")
            Text(notice)
                .font(.callout)
                .accessibilityIdentifier("notes-note-notice")
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(nsColor: .systemRed))
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("notes-note")
    }

    // MARK: - Тулбар раздела

    private var notesToolbar: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            searchField
                .frame(width: 248)
            Button {
                model.loadNotes(force: true)
            } label: {
                Image(systemName: "arrow.clockwise")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Перечитать заметки из «Заметок»")
            .accessibilityLabel("Обновить заметки")
            .accessibilityIdentifier("notes-refresh")
            EllipsisMenu(label: "Действия с папками", identifier: "notes-menu", framed: false) {
                Button("Новая папка…") {
                    openNewFolder()
                }
                .accessibilityIdentifier("notes-new-folder")
            }
            Button {
                startCreate()
            } label: {
                Label("Новая заметка", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .keyboardShortcut("n", modifiers: .command)
            .accessibilityLabel("Новая заметка")
            .accessibilityIdentifier("notes-create")
        }
        .padding(.horizontal, AvedoSpacing.page)
        .padding(.vertical, 8)
    }

    private var searchField: some View {
        HStack(spacing: 4) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Поиск по заметкам", text: $query)
                .textFieldStyle(.plain)
                .accessibilityIdentifier("notes-search")
            if !query.isEmpty {
                Button {
                    query = ""
                    debouncedQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("notes-search-clear")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
    }

    private var isSearching: Bool {
        !debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var activeQuery: String {
        isSearching ? debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines) : ""
    }

    // MARK: - Левая колонка: дерево

    private struct TreeRowItem: Identifiable {
        let node: NotesWikiNode
        let depth: Int
        let expanded: Bool
        var id: String { node.id }
    }

    private var visibleTreeRows: [TreeRowItem] {
        var result: [TreeRowItem] = []
        func append(_ nodes: [NotesWikiNode], depth: Int) {
            for node in nodes {
                let hasChildren = !node.children.isEmpty
                let isExpanded = hasChildren && expanded.contains(node.id)
                result.append(TreeRowItem(node: node, depth: depth, expanded: isExpanded))
                if isExpanded {
                    append(node.children, depth: depth + 1)
                }
            }
        }
        append(model.notesWikiTree, depth: 0)
        return result
    }

    private var treePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Папки и сущности")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(.tertiary)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(visibleTreeRows) { row in
                        NotesTreeRow(
                            node: row.node,
                            depth: row.depth,
                            isSelected: selectedNodeID == row.node.id,
                            isExpanded: row.expanded,
                            hasChildren: !row.node.children.isEmpty,
                            icon: icon(for: row.node),
                            count: treeCount(for: row.node),
                            onToggle: { toggle(row.node.id) },
                            onSelect: { selectNode(row.node.id) }
                        )
                    }
                }
                .padding(.horizontal, 5)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("notes-tree")
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private func treeCount(for node: NotesWikiNode) -> Int {
        node.totalCount
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    private func selectNode(_ id: String) {
        stopInlineEditing()
        selectedNodeID = id
        showsTaskPicker = false
        if !query.isEmpty { query = "" }
        if !debouncedQuery.isEmpty { debouncedQuery = "" }
        expandAncestors(of: id)
        let list = model.notes(in: currentNode)
        if let first = list.first {
            if model.notesSelectedID == first.id, model.notesNote?.id == first.id {
                readerOpen = true
            } else {
                model.openNote(first.id)
                readerOpen = true
            }
        } else {
            readerOpen = false
        }
    }

    private func expandAncestors(of id: String) {
        let snapshot = model.notesWikiSnapshot
        var current = snapshot.nodes[id]
        var seen = Set<String>()
        while let item = current {
            guard let parentID = item.parentID, let parent = snapshot.nodes[parentID] else { break }
            guard seen.insert(parentID).inserted else { break }
            expanded.insert(parentID)
            current = parent
        }
    }

    private func focusNode(_ id: String) {
        selectedNodeID = id
        expandAncestors(of: id)
    }

    // MARK: - Средняя колонка: список заметок

    private var currentNode: NotesWikiNode {
        let snapshot = model.notesWikiSnapshot
        if let node = snapshot.nodes[selectedNodeID] {
            return node
        }
        if let all = snapshot.nodes["all"] {
            return all
        }
        return NotesWikiNode(id: "all", kind: .all, title: NotesWiki.allTitle, noteCount: 0, totalCount: 0)
    }

    private var listPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            listHeader
            Divider()
            if isSearching {
                searchResultsList
            } else {
                nodeNotesList
            }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private var listHeader: some View {
        VStack(alignment: .leading, spacing: 5) {
            if isSearching {
                Text("Поиск по всем заметкам")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: String(format: deskLocalized("Поиск: «%@»"), activeQuery))
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .accessibilityIdentifier("notes-search-title")
                    Spacer(minLength: 4)
                    Text(verbatim: String(format: deskLocalized("Найдено: %d"), searchResults.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .accessibilityIdentifier("notes-search-count")
                }
            } else {
                breadcrumbs(currentNode)
                let count = model.notesCount(for: currentNode)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(currentNode.title)
                        .font(.system(size: 15, weight: .bold))
                        .lineLimit(1)
                        .accessibilityIdentifier("notes-entity-title")
                    Spacer(minLength: 4)
                    Text(verbatim: headerSubtitle(currentNode, notesCount: count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 11)
        .padding(.bottom, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func breadcrumbs(_ node: NotesWikiNode) -> some View {
        let chain = nodeChain(node)
        return HStack(spacing: 4) {
            ForEach(chain.indices, id: \.self) { index in
                let item = chain[index]
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                if index == chain.count - 1 {
                    Text(item.title)
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Button {
                        selectNode(item.id)
                    } label: {
                        Text(item.title)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notes-crumb-\(item.id)")
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("notes-breadcrumbs")
    }

    private var nodeNotesList: some View {
        let node = currentNode
        let notes = model.notes(in: node)
        return ScrollView {
            if notes.isEmpty {
                emptyNodeState(node)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(notes) { note in
                        noteRow(note, showPath: false)
                    }
                }
                .accessibilityIdentifier("notes-list")
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var searchResultsList: some View {
        let results = searchResults
        return ScrollView {
            if results.isEmpty {
                emptySearchState
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(results) { note in
                        noteRow(note, showPath: true)
                    }
                }
                .accessibilityIdentifier("notes-list")
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("notes-search-results")
    }

    private func noteRow(_ note: AvedoNoteSummary, showPath: Bool) -> some View {
        NotesNoteRow(
            note: note,
            dateText: NotesText.listDate(note.modified),
            snippet: noteSnippet(note),
            path: showPath ? folderPath(for: note) : "",
            protected: note.protected,
            attachments: attachmentsCount(for: note),
            query: activeQuery,
            selected: model.notesSelectedID == note.id,
            canCopyText: !note.protected,
            canCreateTextCopy: model.canCreateTextCopy(of: note.id),
            onOpen: {
                openNote(note.id)
            },
            onOpenInNotes: {
                model.showNoteInApp(note.id)
            },
            onCopyText: {
                copyNoteText(note.id)
            },
            onCreateTextCopy: {
                model.createTextCopy(of: note.id)
            }
        )
    }

    @ViewBuilder
    private func emptyNodeState(_ node: NotesWikiNode) -> some View {
        VStack(spacing: 7) {
            Image(systemName: "note.text")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(node.kind.isEntity ? "Заметок пока нет" : "Заметок нет"))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            if model.notesIndexEntries.isEmpty {
                Text("Нет проиндексированных заметок.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
            Button {
                startCreate()
            } label: {
                Label("Новая заметка", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("notes-empty-create")
        }
        .padding(.vertical, 44)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("notes-empty")
    }

    private var emptySearchState: some View {
        VStack(spacing: 7) {
            Image(systemName: "note.text")
                .font(.system(size: 26))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("Ничего не найдено")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
            if model.notesIndexEntries.isEmpty {
                Text("Нет проиндексированных заметок.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 44)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("notes-empty")
    }

    private func noteSnippet(_ note: AvedoNoteSummary) -> String {
        if note.protected {
            return deskLocalized("Текст защищённой заметки недоступен для просмотра.")
        }
        if let entry = model.notesIndexEntries[note.id],
           !entry.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return NotesText.snippet(from: entry.body)
        }
        if let body = model.notesNote, body.id == note.id, !body.plaintext.isEmpty {
            return NotesText.snippet(from: body.plaintext)
        }
        return ""
    }

    private func attachmentsCount(for note: AvedoNoteSummary) -> Int {
        let indexed = model.notesIndexEntries[note.id]?.attachments ?? 0
        if let body = model.notesNote, body.id == note.id {
            return max(indexed, max(body.attachments, body.attachmentItems.count))
        }
        return indexed
    }

    private func folderPath(for note: AvedoNoteSummary) -> String {
        if let path = entityPath(forFolderID: note.folderID) {
            return path
        }
        if let node = model.notesWikiSnapshot.nodes.values.first(where: { $0.folderID == note.folderID }) {
            return nodePath(node)
        }
        return note.folderName
    }

    private func openNote(_ id: String) {
        stopInlineEditing()
        showsTaskPicker = false
        model.openNote(id)
        readerOpen = true
    }

    /// Пишет в буфер обмена только простой текст заметки; отказ модели
    /// остаётся в `notesNoteNotice`.
    private func copyNoteText(_ id: String) {
        guard let text = model.copyNoteText(id) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    // MARK: - Правая колонка: читалка и редактор

    private var isEditingInline: Bool {
        editID != nil && editID == model.notesSelectedID
    }

    private var deleteMessage: String {
        let id = deleteID ?? ""
        let title = summary(for: id)?.displayTitle ?? model.notesNote?.title ?? deskLocalized("Заметка")
        return String(format: deskLocalized("«%@» попадёт в «Недавно удалённые» в Заметках."), title)
    }

    @ViewBuilder
    private var readerPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            readerTopBar
            Divider()
            if isEditingInline {
                inlineEditor
            } else if model.notesNoteLoading {
                ProgressView("Чтение заметки…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if readerOpen,
                      let id = model.notesSelectedID,
                      let body = model.notesNote,
                      body.id == id {
                readerContent(body)
            } else {
                AvedoPlaceholder(title: "Заметка не выбрана", systemImage: "note.text")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("notes-no-selection")
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("notes-reader")
    }

    private var readerTopBar: some View {
        HStack(spacing: 6) {
            if readerOpen, model.notesSelectedID != nil {
                Button {
                    stopInlineEditing()
                    readerOpen = false
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .help("Вернуться к списку заметок")
                .accessibilityLabel("К списку")
                .accessibilityIdentifier("notes-back")
            }
            Image(systemName: "folder")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
            if isEditingInline {
                Text(verbatim: "\(deskLocalized("Правка")) · \(readerContext)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                Text(readerContext)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(readerContext)
                    .accessibilityIdentifier("notes-reader-context")
            }
            Spacer(minLength: 0)
            if !isEditingInline,
               let id = model.notesSelectedID,
               let body = model.notesNote,
               body.id == id {
                readerActions(body)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var readerContext: String {
        guard let id = model.notesSelectedID else { return "" }
        let summary = model.notesNote?.summary ?? summary(for: id)
        if let folderID = summary?.folderID, let path = entityPath(forFolderID: folderID) {
            return path
        }
        if let name = summary?.folderName, !name.isEmpty {
            return name
        }
        return ""
    }

    @ViewBuilder
    private func readerActions(_ body: AvedoNoteBody) -> some View {
        let safety = model.noteEditSafety(for: body.id)
        let locked = safety == .locked
        let canMove = hasMoveDestinations(for: body)
        let plainForCopy = model.notePlainTextForCopy(body.id)
        let canTextCopy = model.canCreateTextCopy(of: body.id)
        HStack(spacing: 2) {
            actionButton(
                "pencil",
                label: "Редактировать",
                help: safety.refusalText ?? "Редактировать заголовок и текст",
                identifier: "notes-edit",
                disabled: !safety.allowsEditingAttempt || model.notesNoteLoading
            ) {
                startEditing(body)
            }
            actionButton(
                "doc.on.doc",
                label: "Скопировать текст",
                help: locked ? "Защищённую паролем заметку скопировать нельзя." : "Скопировать текст",
                identifier: "notes-copy-text",
                disabled: locked || plainForCopy == nil || model.notesNoteLoading
            ) {
                copyNoteText(body.id)
            }
            if canTextCopy {
                actionButton(
                    "doc.badge.plus",
                    label: "Создать текстовую копию",
                    help: "Создать текстовую копию",
                    identifier: "notes-create-text-copy",
                    disabled: model.notesNoteLoading
                ) {
                    model.createTextCopy(of: body.id)
                }
            }
            actionButton(
                "folder",
                label: "Переместить",
                help: locked ? "Защищённую паролем заметку переместить нельзя" : "Переместить заметку в сущность или папку",
                identifier: "notes-move",
                disabled: locked || !canMove || model.notesNoteLoading
            ) {
                presentMove(body)
            }
            actionButton(
                "trash",
                label: "Удалить",
                help: locked ? "Защищённую паролем заметку удалить нельзя" : "Удалить заметку",
                identifier: "notes-delete",
                disabled: locked || model.notesNoteLoading
            ) {
                deleteID = body.id
                showsDeleteConfirm = true
            }
            Button {
                model.taskNoteNotice = nil
                showsTaskPicker.toggle()
            } label: {
                Image(systemName: "checklist")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Привязать заметку к задаче или создать задачу из заметки")
            .accessibilityLabel("К задачам")
            .accessibilityIdentifier("notes-to-tasks")
            .popover(isPresented: $showsTaskPicker, arrowEdge: .bottom) {
                NotesTaskPicker(model: model, note: body, isPresented: $showsTaskPicker)
            }
            Divider()
                .frame(height: 16)
                .padding(.horizontal, 4)
            actionButton(
                "arrow.up.right.square",
                label: "Открыть в Заметках",
                help: "Открыть в Заметках",
                identifier: "notes-open-in-app"
            ) {
                model.showNoteInApp(body.id)
            }
        }
    }

    private func actionButton(
        _ systemImage: String,
        label: String,
        help: String,
        identifier: String,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .frame(width: 18, height: 18)
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(LocalizedStringKey(help))
        .accessibilityLabel(Text(LocalizedStringKey(label)))
        .accessibilityIdentifier(identifier)
    }

    private func readerContent(_ body: AvedoNoteBody) -> some View {
        let safety = model.noteEditSafety(for: body.id)
        let locked = safety == .locked
        let title = body.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? deskLocalized("Без названия")
            : body.title
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                highlighted(title, query: activeQuery)
                    .font(.system(size: 22, weight: .bold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("notes-note-title")
                readerMeta(body, safety: safety)
                    .padding(.top, 6)
                    .padding(.bottom, 14)
                readOnlyBanner(body, safety: safety)
                linkedTasksRow(body)
                attachmentsBlock(body)
                if locked {
                    lockedBodyCard
                        .padding(.top, 4)
                } else {
                    Divider()
                        .padding(.bottom, 16)
                    bodyView(body.plaintext, query: activeQuery)
                        .accessibilityIdentifier("notes-body")
                }
            }
            .padding(.horizontal, 30)
            .padding(.top, 26)
            .padding(.bottom, 48)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func readerMeta(_ body: AvedoNoteBody, safety: NoteEditSafety) -> some View {
        let summary = body.summary ?? summary(for: body.id)
        let protected = summary?.protected == true
            || model.notesIndexEntries[body.id]?.protected == true
            || body.summary?.protected == true
        let attachments = max(body.attachments, body.attachmentItems.count)
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            if let summary {
                Text(verbatim: detailMeta(summary, attachments: attachments))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notes-note-meta")
            }
            if protected {
                metaPill("Защищена паролем", systemImage: "lock", color: Color(nsColor: .systemRed))
            }
            switch safety {
            case .protected(let protection):
                metaPill(
                    "Только просмотр",
                    systemImage: protection == .attachments ? "paperclip" : "textformat",
                    color: Color(nsColor: .systemOrange)
                )
            default:
                EmptyView()
            }
            Spacer(minLength: 0)
        }
    }

    private func metaPill(_ title: LocalizedStringKey, systemImage: String, color: Color) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 10.5, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            .foregroundStyle(color)
    }

    @ViewBuilder
    private func readOnlyBanner(_ body: AvedoNoteBody, safety: NoteEditSafety) -> some View {
        switch safety {
        case .locked:
            readOnlyBannerPanel(
                icon: "lock",
                title: "Защищена паролем",
                message: "Заметку нельзя изменить, скопировать, переместить или удалить в Avedo. Откройте её в «Заметках», чтобы снять защиту.",
                color: Color(nsColor: .systemRed)
            ) {
                Button {
                    model.showNoteInApp(body.id)
                } label: {
                    Label("Открыть в Заметках", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("notes-open-in-notes")
            }
            .padding(.bottom, 14)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-read-only")
        case .protected(let protection):
            let isAttachments = protection == .attachments
            let canTextCopy = model.canCreateTextCopy(of: body.id)
            readOnlyBannerPanel(
                icon: isAttachments ? "paperclip" : "textformat",
                title: "Только просмотр",
                message: isAttachments
                    ? "В заметке есть вложения — правка доступна в приложении «Заметки»."
                    : "В заметке есть форматирование — правка доступна в приложении «Заметки».",
                color: Color(nsColor: .systemOrange)
            ) {
                Button {
                    model.createTextCopy(of: body.id)
                } label: {
                    Label("Текстовая копия", systemImage: "doc.badge.plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canTextCopy || model.notesNoteLoading)
                .accessibilityIdentifier("notes-banner-create-text-copy")
                Button {
                    model.showNoteInApp(body.id)
                } label: {
                    Label("Открыть в Заметках", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("notes-open-in-notes")
            }
            .padding(.bottom, 14)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-read-only")
        case .editable, .unknown:
            EmptyView()
        }
    }

    private func readOnlyBannerPanel<Actions: View>(
        icon: String,
        title: String,
        message: String,
        color: Color,
        @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(color)
                .padding(.top, 1)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 12, weight: .semibold))
                    Text(LocalizedStringKey(message))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    actions()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(color.opacity(0.25)))
    }

    private var lockedBodyCard: some View {
        VStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 28))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text("Текст защищённой заметки не отображается")
                .font(.headline)
                .multilineTextAlignment(.center)
            Text("Откройте заметку в приложении «Заметки» и снимите защиту паролем, чтобы прочитать её здесь.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .padding(.vertical, 50)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color(nsColor: .windowBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color(nsColor: .separatorColor), style: StrokeStyle(lineWidth: 1, dash: [4]))
        )
    }

    private func bodyView(_ text: String, query: String) -> some View {
        let blocks = bodyBlocks(text)
        return Group {
            if blocks.isEmpty {
                Text("Пустая заметка")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .paragraph(let line):
                            highlighted(line, query: query)
                                .font(.system(size: 13.5))
                                .lineSpacing(4)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        case .bullets(let items):
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text("•")
                                            .foregroundStyle(.secondary)
                                        highlighted(item, query: query)
                                            .font(.system(size: 13.5))
                                            .lineSpacing(3)
                                            .textSelection(.enabled)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(.leading, 6)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private enum NotesBodyBlock {
        case paragraph(String)
        case bullets([String])
    }

    private func bodyBlocks(_ text: String) -> [NotesBodyBlock] {
        var blocks: [NotesBodyBlock] = []
        var bullets: [String] = []
        func flushBullets() {
            if !bullets.isEmpty {
                blocks.append(.bullets(bullets))
                bullets = []
            }
        }
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("- ") {
                bullets.append(String(line.dropFirst(2)))
                continue
            }
            flushBullets()
            if line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
            blocks.append(.paragraph(line))
        }
        flushBullets()
        return blocks
    }

    private func highlighted(_ text: String, query: String) -> Text {
        var result = AttributedString()
        let ranges = NotesText.highlightRanges(in: text, query: query)
        guard !ranges.isEmpty else { return Text(text) }
        var cursor = text.startIndex
        for range in ranges {
            if cursor < range.lowerBound {
                result.append(AttributedString(String(text[cursor..<range.lowerBound])))
            }
            var match = AttributedString(String(text[range]))
            match.backgroundColor = Color.yellow.opacity(0.34)
            result.append(match)
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            result.append(AttributedString(String(text[cursor...])))
        }
        return Text(result)
    }

    @ViewBuilder
    private func linkedTasksRow(_ body: AvedoNoteBody) -> some View {
        let cards = model.linkedCards(for: body.id)
        if !cards.isEmpty {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("Задачи:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ForEach(cards) { card in
                        linkedTaskButton(card)
                    }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Задачи:")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    ForEach(cards) { card in
                        linkedTaskButton(card)
                    }
                }
            }
            .padding(.bottom, 12)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-linked-tasks-row")
        }
    }

    @ViewBuilder
    private func attachmentsBlock(_ body: AvedoNoteBody) -> some View {
        if body.attachments > 0 {
            let items = body.attachmentItems
            let count = max(body.attachments, items.count)
            let locked = model.noteEditSafety(for: body.id) == .locked
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "paperclip")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(String(format: deskLocalized("Вложения (%d)"), count))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                if locked {
                    Text("Список вложений защищённой паролем заметки не показывается.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if items.isEmpty {
                    EmptyView()
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            attachmentRow(item, index: index + 1)
                        }
                    }
                }
                if !locked {
                    Button {
                        model.showNoteInApp(body.id)
                    } label: {
                        Label("Открыть заметку в Заметках", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Открыть заметку в приложении «Заметки», чтобы посмотреть вложения")
                    .accessibilityIdentifier("notes-attachments-open-in-app")
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(nsColor: .separatorColor)))
            .padding(.bottom, 14)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-attachments")
        }
    }

    @ViewBuilder
    private func attachmentRow(_ item: AvedoNoteAttachment, index: Int) -> some View {
        let trimmedName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = trimmedName.isEmpty ? "Вложение \(index)" : trimmedName
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "paperclip")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(display)
                .font(.system(size: 12))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            if let caption = attachmentCaption(item) {
                Text(caption)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .help(attachmentHelp(item, display: display))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("note-attachment-\(index)")
    }

    private func attachmentCaption(_ item: AvedoNoteAttachment) -> String? {
        if let type = item.contentType?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty {
            return type
        }
        if let identifier = item.contentIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !identifier.isEmpty {
            return identifier
        }
        return nil
    }

    private func attachmentHelp(_ item: AvedoNoteAttachment, display: String) -> String {
        var lines = [display]
        if let identifier = item.contentIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !identifier.isEmpty {
            lines.append("contentIdentifier: \(identifier)")
        }
        if let type = item.contentType?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty {
            lines.append("Тип: \(type)")
        }
        return lines.joined(separator: "\n")
    }

    private func linkedTaskButton(_ card: WorkCard) -> some View {
        Button {
            model.open(card.id)
        } label: {
            Text(card.title)
                .lineLimit(1)
        }
        .buttonStyle(.link)
        .help("Открыть задачу «\(card.title)»")
        .accessibilityIdentifier("notes-linked-task-\(card.id)")
    }

    // MARK: - Встроенный редактор

    private var inlineEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Заголовок", text: $editTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 22, weight: .bold))
                    .accessibilityIdentifier("notes-edit-title")
                Divider()
                    .padding(.top, 10)
                    .padding(.bottom, 12)
                TextEditor(text: $editBody)
                    .font(.system(size: 13.5))
                    .frame(minHeight: 360)
                    .scrollContentBackground(.hidden)
                    .accessibilityIdentifier("notes-edit-body")
                Divider()
                    .padding(.top, 10)
                HStack(spacing: 8) {
                    AvedoAutosaveFeedback(
                        state: notesAutoState,
                        canUndo: editUndo != nil && !editSaving,
                        identifier: "notes",
                        onUndo: { undoNoteEdit() }
                    )
                    Spacer(minLength: 0)
                    Button("Готово") {
                        closeNoteEditor()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
                    .disabled(editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("notes-edit-close")
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 30)
            .padding(.top, 24)
            .padding(.bottom, 44)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: editTitle) { _ in scheduleNoteAutosave() }
        .onChange(of: editBody) { _ in scheduleNoteAutosave() }
        .onDisappear { flushNoteAutosave() }
    }

    private func stopInlineEditing() {
        guard editID != nil else { return }
        flushNoteAutosave()
        editAutosave.cancel()
        editID = nil
        editToken += 1
        editUndo = nil
        editError = nil
        editHasSaved = false
    }

    private func hasMoveDestinations(for body: AvedoNoteBody) -> Bool {
        let current = (body.summary ?? summary(for: body.id))?.folderID ?? ""
        let folders = model.notesFolders.contains { $0.id != current }
        let entities = !moveEntities(excludingFolderID: current).isEmpty
        return folders || entities
    }

    private func detailMeta(_ summary: AvedoNoteSummary, attachments: Int) -> String {
        var parts: [String] = []
        if summary.modified > 0 {
            parts.append("изменена " + Date(timeIntervalSince1970: summary.modified).formatted(AvedoDateText.dateTime))
        }
        if attachments > 0 { parts.append("вложений: \(attachments)") }
        return parts.joined(separator: " · ")
    }

    private func startEditing(_ body: AvedoNoteBody) {
        switch model.noteEditSafety(for: body.id) {
        case .editable:
            openEditor(body)
        case .unknown:
            model.prepareNoteForEditing(body.id) { fresh in
                guard let fresh, model.noteEditSafety(for: fresh.id).canEdit else { return }
                openEditor(fresh)
            }
        case .protected, .locked:
            return
        }
    }

    private func openEditor(_ body: AvedoNoteBody) {
        editAutosave.cancel()
        editToken += 1
        editID = body.id
        editTitle = body.title
        editBody = body.plaintext
        editSavedTitle = body.title
        editSavedBody = body.plaintext
        editError = nil
        editHasSaved = false
        editUndo = nil
        showsTaskPicker = false
    }

    private var currentNoteEdit: NoteEditDraft {
        NoteEditDraft(title: editTitle, body: editBody)
    }

    /// Заголовок обязателен; недописанный или пустой заголовок не затирает
    /// сохранённую заметку.
    private func noteEditNeedsSave(_ draft: NoteEditDraft) -> Bool {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        return title != editSavedTitle || draft.body != editSavedBody
    }

    private func scheduleNoteAutosave() {
        editAutosave.schedule(
            check: { noteEditNeedsSave(currentNoteEdit) },
            write: { saveNote(currentNoteEdit) }
        )
    }

    private func flushNoteAutosave() {
        editAutosave.flush(
            check: { noteEditNeedsSave(currentNoteEdit) },
            write: { saveNote(currentNoteEdit) }
        )
    }

    /// Одна запись за раз: пока идёт сохранение, последнее состояние
    /// запоминается и уходит следующим после ответа «Заметок».
    private func saveNote(_ draft: NoteEditDraft, recordsUndo: Bool = true) {
        guard let id = editID ?? model.notesNote?.id else { return }
        guard noteEditNeedsSave(draft) else { return }
        if editSaving {
            editPending[id] = draft
            return
        }
        writeNote(draft, id: id, recordsUndo: recordsUndo)
    }

    private func writeNote(_ draft: NoteEditDraft, id: String, recordsUndo: Bool = true) {
        editSaving = true
        let token = editToken
        model.updateNote(id: id, title: draft.title, body: draft.body) { ok in
            editSaving = false
            if token == editToken, editID == id {
                if ok {
                    let previous = NoteEditDraft(title: editSavedTitle, body: editSavedBody)
                    editSavedTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    editSavedBody = draft.body
                    editHasSaved = true
                    editError = nil
                    if recordsUndo {
                        let saved = NoteEditDraft(title: editSavedTitle, body: editSavedBody)
                        editUndo = previous == saved ? nil : previous
                    }
                } else {
                    editError = deskLocalized(
                        model.notesNoteNotice ?? "Не удалось изменить заметку — попробуйте ещё раз."
                    )
                }
            }
            drainPendingNotes()
        }
    }

    /// Короткий статус редактора: причина недопустимого черновика,
    /// ожидание записи, сохранённое состояние или ошибка «Заметок».
    private var notesAutoState: AvedoAutosaveState {
        if editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .invalid(deskLocalized("Впишите заголовок заметки."))
        }
        if let editError { return .failed(editError) }
        if editSaving || noteEditNeedsSave(currentNoteEdit) { return .pending }
        return editHasSaved ? .saved : .idle
    }

    /// Один шаг отмены: возвращает предыдущее сохранённое состояние в поля и
    /// записывает его заново, не записывая новый шаг отмены.
    private func undoNoteEdit() {
        guard let undo = editUndo, !editSaving else { return }
        // Отменяем только свою последнюю запись: если заметку успели изменить
        // снаружи, чужое состояние не затираем.
        guard let note = model.notesNote, note.id == editID else {
            editUndo = nil
            editError = deskLocalized("Не удалось отменить.")
            return
        }
        let storedTitle = note.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard storedTitle == editSavedTitle, note.plaintext == editSavedBody else {
            editUndo = nil
            editError = deskLocalized("Не удалось отменить.")
            return
        }
        editAutosave.cancel()
        editPending.removeAll()
        editUndo = nil
        editError = nil
        editTitle = undo.title
        editBody = undo.body
        saveNote(undo, recordsUndo: false)
    }

    /// Следующая отложенная запись уходит только после ответа «Заметок».
    /// Состояние, которое уже совпадает с сохранённым в открытом редакторе,
    /// пропускается, чтобы досохранение при закрытии не удваивало запись.
    private func drainPendingNotes() {
        while let next = editPending.first {
            editPending.removeValue(forKey: next.key)
            if next.key == editID, !noteEditNeedsSave(next.value) { continue }
            writeNote(next.value, id: next.key)
            return
        }
    }

    private func closeNoteEditor() {
        guard !editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        flushNoteAutosave()
        editAutosave.cancel()
        editID = nil
        editToken += 1
        editUndo = nil
        editError = nil
        editHasSaved = false
    }

    // MARK: - Перемещение

    private struct MoveEntityOption: Identifiable {
        let node: NotesWikiNode
        let path: String
        var id: String { node.id }
    }

    private func presentMove(_ body: AvedoNoteBody) {
        let summary = body.summary ?? summary(for: body.id)
        moveNoteID = body.id
        moveFolderID = summary?.folderID ?? ""
        activeSheet = .move
    }

    private func moveEntities(excludingFolderID folderID: String) -> [MoveEntityOption] {
        let snapshot = model.notesWikiSnapshot
        var options: [MoveEntityOption] = []
        for node in snapshot.nodes.values where node.kind.isEntity {
            if !folderID.isEmpty, node.folderID == folderID { continue }
            options.append(MoveEntityOption(node: node, path: nodePath(node)))
        }
        return options.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    private func nodeID(forFolderID folderID: String) -> String? {
        guard !folderID.isEmpty else { return nil }
        let snapshot = model.notesWikiSnapshot
        if let other = snapshot.nodes.values.first(where: { $0.kind == .otherFolder && $0.folderID == folderID }) {
            return other.id
        }
        if let entity = snapshot.nodes.values.first(where: { $0.kind.isEntity && $0.folderID == folderID }) {
            return entity.id
        }
        return nil
    }

    private var moveSheet: some View {
        let noteID = moveNoteID ?? model.notesSelectedID ?? ""
        let entities = moveEntities(excludingFolderID: moveFolderID)
        let folders = model.notesFolders.filter { $0.id != moveFolderID }
        let title = summary(for: noteID)?.displayTitle ?? model.notesNote?.title ?? "Заметка"
        return VStack(alignment: .leading, spacing: 10) {
            Text("Переместить заметку")
                .font(.headline)
            Text(title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !entities.isEmpty {
                        Text("Сущности")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(entities) { option in
                                Button {
                                    activeSheet = nil
                                    model.moveNote(id: noteID, to: option.node) { ok in
                                        guard ok else { return }
                                        focusNode(option.node.id)
                                        readerOpen = true
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: icon(for: option.node))
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 18)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(option.node.title)
                                                .lineLimit(1)
                                            Text(option.path)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("notes-move-entity-\(option.node.id)")
                            }
                        }
                        .padding(4)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(nsColor: .separatorColor)))
                    }
                    if !folders.isEmpty {
                        Text("Папки «Заметок»")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .padding(.top, entities.isEmpty ? 0 : 4)
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(folders) { folder in
                                Button {
                                    activeSheet = nil
                                    model.moveNote(id: noteID, folderID: folder.id) { ok in
                                        guard ok else { return }
                                        if let target = nodeID(forFolderID: folder.id) {
                                            focusNode(target)
                                        }
                                        readerOpen = true
                                    }
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "folder")
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 18)
                                        Text(folderLabel(folder))
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("notes-move-folder-\(folder.id)")
                            }
                        }
                        .padding(4)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color(nsColor: .separatorColor)))
                    }
                    if entities.isEmpty && folders.isEmpty {
                        Text("Нет доступных мест для переноса.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack {
                Spacer(minLength: 0)
                Button("Отмена") {
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("notes-move-cancel")
            }
        }
        .padding(18)
        .frame(width: 460, height: 460)
        .accessibilityIdentifier("notes-move-sheet")
    }

    // MARK: - Создание заметки и папки

    private var createTargets: [CreateTarget] {
        let snapshot = model.notesWikiSnapshot
        var result: [CreateTarget] = []
        var seenFolders = Set<String>()
        for node in snapshot.nodes.values where node.kind.isEntity {
            result.append(CreateTarget(
                id: "entity:\(node.id)",
                title: node.title,
                path: nodePath(node),
                icon: icon(for: node),
                entity: node,
                folderID: node.folderID,
                nodeID: node.id
            ))
            if let folderID = node.folderID, !folderID.isEmpty {
                seenFolders.insert(folderID)
            }
        }
        let nodeFolders = Set(snapshot.nodes.values.compactMap(\.folderID))
        for node in snapshot.nodes.values where node.kind == .otherFolder {
            guard let folderID = node.folderID, !folderID.isEmpty, seenFolders.insert(folderID).inserted else { continue }
            result.append(CreateTarget(
                id: "folder:\(folderID)",
                title: node.title,
                path: nodePath(node),
                icon: icon(for: node),
                entity: nil,
                folderID: folderID,
                nodeID: node.id
            ))
        }
        for folder in model.notesFolders {
            let folderID = folder.id
            guard !folderID.isEmpty,
                  !seenFolders.contains(folderID),
                  !nodeFolders.contains(folderID) else { continue }
            seenFolders.insert(folderID)
            result.append(CreateTarget(
                id: "folder:\(folderID)",
                title: folderLabel(folder),
                path: folderLabel(folder),
                icon: "folder",
                entity: nil,
                folderID: folderID,
                nodeID: nil
            ))
        }
        result.sort { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
        let fallback = deskLocalized("Папка по умолчанию")
        result.append(CreateTarget(
            id: "default",
            title: fallback,
            path: fallback,
            icon: "folder",
            entity: nil,
            folderID: nil,
            nodeID: nil
        ))
        return result
    }

    private func defaultCreateTargetID() -> String {
        let targets = createTargets
        let node = currentNode
        if node.kind.isEntity, targets.contains(where: { $0.id == "entity:\(node.id)" }) {
            return "entity:\(node.id)"
        }
        if let folderID = node.folderID, !folderID.isEmpty,
           targets.contains(where: { $0.id == "folder:\(folderID)" }) {
            return "folder:\(folderID)"
        }
        return "default"
    }

    private func startCreate() {
        stopInlineEditing()
        showsTaskPicker = false
        createSaving = false
        newTitle = ""
        newBody = ""
        let targets = createTargets
        let preferred = defaultCreateTargetID()
        createTargetID = targets.contains(where: { $0.id == preferred }) ? preferred : targets.last?.id
        activeSheet = .create
    }

    private var noteAccounts: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for folder in model.notesFolders {
            let account = folder.account
            if !account.isEmpty, seen.insert(account).inserted {
                result.append(account)
            }
        }
        return result
    }

    private func openNewFolder() {
        newFolderName = ""
        let accounts = noteAccounts
        let selectedFolderID = model.notesWikiSnapshot.nodes[selectedNodeID]?.folderID
        if let selectedFolderID,
           let selected = model.notesFolders.first(where: { $0.id == selectedFolderID }),
           accounts.contains(selected.account) {
            newFolderAccount = selected.account
        } else {
            newFolderAccount = accounts.first ?? ""
        }
        folderSaving = false
        activeSheet = .folder
    }

    private var emptyState: some View {
        AvedoPlaceholder(
            title: "Заметок нет",
            message: "В «Заметках» пока нет папок и заметок или доступ ещё не выдан."
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("notes-empty-all")
    }

    private var createSheet: some View {
        let targets = createTargets
        return VStack(alignment: .leading, spacing: 12) {
            Text("Новая заметка")
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("Папка")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Папка", selection: $createTargetID) {
                    ForEach(targets) { target in
                        Text(target.path).tag(Optional(target.id))
                    }
                }
                .labelsHidden()
                .accessibilityIdentifier("notes-create-folder")
            }
            .accessibilityIdentifier("notes-create-target")
            VStack(alignment: .leading, spacing: 4) {
                Text("Заголовок")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Заголовок", text: $newTitle)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("notes-create-title")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Текст")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $newBody)
                    .font(.body)
                    .frame(minHeight: 180)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                    .accessibilityIdentifier("notes-create-body")
            }
            HStack {
                if newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("Впишите заголовок заметки.")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
                Spacer(minLength: 0)
                Button("Отмена") {
                    createSaving = false
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("notes-create-cancel")
                Button("Создать") {
                    submitCreate()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(createSaving || newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("notes-create-submit")
            }
        }
        .padding(18)
        .frame(width: 460, height: 430)
    }

    private func submitCreate() {
        let targets = createTargets
        let target = targets.first(where: { $0.id == createTargetID })
        if let entity = target?.entity {
            createSaving = true
            let title = newTitle
            let body = newBody
            model.createNote(in: entity, title: title, body: body) { summary in
                createSaving = false
                activeSheet = nil
                if summary != nil {
                    focusNode(entity.id)
                    readerOpen = true
                }
            }
        } else {
            let folderID = target?.folderID
            let nodeID = target?.nodeID ?? folderID.flatMap { nodeID(forFolderID: $0) }
            model.createNote(title: newTitle, body: newBody, folderID: folderID)
            activeSheet = nil
            if let nodeID {
                focusNode(nodeID)
            }
            readerOpen = true
        }
    }

    private var newFolderSheet: some View {
        let accounts = noteAccounts
        return VStack(alignment: .leading, spacing: 12) {
            Text("Новая папка")
                .font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("Название папки")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Название папки", text: $newFolderName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("notes-new-folder-name")
            }
            if !accounts.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Аккаунт")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("Аккаунт", selection: $newFolderAccount) {
                        ForEach(accounts, id: \.self) { account in
                            Text(account).tag(account)
                        }
                    }
                    .labelsHidden()
                    .accessibilityIdentifier("notes-new-folder-account")
                }
            }
            HStack {
                Spacer(minLength: 0)
                Button("Отмена") {
                    folderSaving = false
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("notes-new-folder-cancel")
                Button("Создать") {
                    folderSaving = true
                    let account = newFolderAccount.isEmpty ? nil : newFolderAccount
                    model.createNoteFolder(name: newFolderName, account: account) { folder in
                        folderSaving = false
                        if folder != nil {
                            activeSheet = nil
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(folderSaving || newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("notes-new-folder-create")
            }
        }
        .padding(18)
        .frame(width: 380, height: accounts.isEmpty ? 190 : 220)
        .onAppear {
            if !accounts.isEmpty, !accounts.contains(newFolderAccount) {
                newFolderAccount = accounts[0]
            }
        }
    }

    // MARK: - Справочники отображения

    private func folderLabel(_ folder: AvedoNoteFolder) -> String {
        folder.account.isEmpty ? folder.name : "\(folder.account) · \(folder.name)"
    }

    private func summary(for id: String) -> AvedoNoteSummary? {
        if let note = model.notesPicture?.notes.first(where: { $0.id == id }) { return note }
        return model.notesIndexEntries[id]?.summary
    }

    private func nodeChain(_ node: NotesWikiNode) -> [NotesWikiNode] {
        let snapshot = model.notesWikiSnapshot
        var chain: [NotesWikiNode] = []
        var seen = Set<String>()
        var current: NotesWikiNode? = snapshot.nodes[node.id] ?? node
        while let item = current {
            guard seen.insert(item.id).inserted else { break }
            chain.append(item)
            if let parentID = item.parentID, let parent = snapshot.nodes[parentID] {
                current = parent
            } else {
                current = nil
            }
        }
        return chain.reversed()
    }

    private func nodePath(_ node: NotesWikiNode) -> String {
        nodeChain(node).map(\.title).joined(separator: " › ")
    }

    private func entityPath(forFolderID folderID: String) -> String? {
        guard !folderID.isEmpty else { return nil }
        let snapshot = model.notesWikiSnapshot
        guard let node = snapshot.nodes.values.first(where: { $0.kind.isEntity && $0.folderID == folderID }) else {
            return nil
        }
        return nodePath(node)
    }

    private func contractKind(for node: NotesWikiNode) -> ContractNodeKind? {
        guard let parentID = node.parentID else { return nil }
        let snapshot = model.notesWikiSnapshot
        if let parent = snapshot.nodes[parentID], case .childGroup(let kind) = parent.kind {
            return kind
        }
        return nil
    }

    private func icon(for node: NotesWikiNode) -> String {
        switch node.kind {
        case .all:
            return "tray.full"
        case .unlinked:
            return "tray"
        case .otherFolders, .otherFolder:
            return "folder"
        case .companiesGroup, .company:
            return "building.2"
        case .contractsGroup, .orphanContractsGroup:
            return "doc.on.doc"
        case .contract:
            return "doc.text"
        case .childGroup(let kind):
            return icon(forContractKind: kind)
        case .contractChild:
            if let kind = contractKind(for: node) {
                return icon(forContractKind: kind)
            }
            return "doc.text"
        case .projectsGroup, .project:
            return "folder"
        case .treeNode:
            return "folder"
        }
    }

    private func icon(forContractKind kind: ContractNodeKind) -> String {
        switch kind {
        case .contract: return "doc.text"
        case .amendment: return "doc.badge.plus"
        case .appendix: return "doc.on.doc"
        case .epic: return "folder"
        case .work: return "hammer"
        }
    }

    private func kindLabel(for node: NotesWikiNode) -> String {
        switch node.kind {
        case .all:
            return deskLocalized("Все заметки")
        case .unlinked:
            return deskLocalized("Без привязки")
        case .otherFolders:
            return deskLocalized("Другие папки Notes")
        case .otherFolder:
            return deskLocalized("Папка «Заметок»")
        case .companiesGroup, .projectsGroup, .contractsGroup, .orphanContractsGroup:
            return deskLocalized("Раздел")
        case .company:
            return deskLocalized("Компания")
        case .contract:
            return deskLocalized("Проект")
        case .childGroup(let kind):
            return NotesWiki.childGroupTitle(kind)
        case .contractChild:
            switch contractKind(for: node) {
            case .amendment: return "Доп. соглашение"
            case .appendix: return "Приложение"
            case .epic: return "Эпик"
            case .work: return "Работа"
            case .contract, .none: return "Документ"
            }
        case .project:
            return deskLocalized("Проект")
        case .treeNode(let kind):
            switch kind {
            case .project: return "Проект"
            case .epic: return "Эпик"
            case .feature: return "Фича"
            case .task: return "Задача"
            }
        }
    }

    private func headerSubtitle(_ node: NotesWikiNode, notesCount: Int) -> String {
        let count = notesCountText(notesCount)
        let label = kindLabel(for: node)
        if label == node.title { return count }
        return "\(label) · \(count)"
    }

    private func notesCountText(_ count: Int) -> String {
        "\(count) " + Plural.word(count, one: "заметка", few: "заметки", many: "заметок")
    }
}

// MARK: - Строка дерева

private struct NotesTreeRow: View {
    let node: NotesWikiNode
    let depth: Int
    let isSelected: Bool
    let isExpanded: Bool
    let hasChildren: Bool
    let icon: String
    let count: Int
    let onToggle: () -> Void
    let onSelect: () -> Void
    @AvedoState private var hovering = false

    var body: some View {
        HStack(spacing: 4) {
            if hasChildren {
                Button(action: onToggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 16, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Свернуть" : "Развернуть")
                .accessibilityIdentifier("notes-tree-toggle-\(node.id)")
            } else {
                Color.clear
                    .frame(width: 16, height: 24)
            }
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundStyle(isSelected ? Color.accentColor : Color(nsColor: .secondaryLabelColor))
                        .frame(width: 14)
                    Text(node.title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.accentColor : Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 2)
                    Text("\(count)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.accentColor : Color(nsColor: .tertiaryLabelColor))
                }
                .padding(.trailing, 7)
                .frame(height: 26)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(background, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(node.title), \(count)")
            .accessibilityIdentifier("notes-tree-node-\(node.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .padding(.leading, CGFloat(min(depth, 6)) * 11)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if isSelected { return Color.accentColor.opacity(0.13) }
        if hovering { return Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        return Color.clear
    }
}

// MARK: - Строка заметки

private struct NotesNoteRow: View {
    let note: AvedoNoteSummary
    let dateText: String
    let snippet: String
    let path: String
    let protected: Bool
    let attachments: Int
    let query: String
    let selected: Bool
    let canCopyText: Bool
    let canCreateTextCopy: Bool
    let onOpen: () -> Void
    let onOpenInNotes: () -> Void
    let onCopyText: () -> Void
    let onCreateTextCopy: () -> Void
    @AvedoState private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    highlighted(note.displayTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(selected ? Color.accentColor : Color(nsColor: .labelColor))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if `protected` {
                        Image(systemName: "lock")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Защищена паролем")
                    }
                    if attachments > 0 {
                        Image(systemName: "paperclip")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .accessibilityLabel("Есть вложения")
                    }
                    if !dateText.isEmpty {
                        Text(dateText)
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                if !snippet.isEmpty {
                    highlighted(snippet)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !path.isEmpty {
                    highlighted(path)
                        .font(.system(size: 10))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: Rectangle())
            .overlay(alignment: .leading) {
                if selected {
                    Rectangle()
                        .fill(Color.accentColor)
                        .frame(width: 3)
                }
            }
            .overlay(alignment: .bottom) {
                Divider()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            Button {
                onOpenInNotes()
            } label: {
                Label("Открыть в Заметках", systemImage: "arrow.up.right.square")
            }
            .accessibilityIdentifier("notes-row-open-in-notes-\(note.id)")
            Button {
                onCopyText()
            } label: {
                Label("Скопировать текст", systemImage: "doc.on.doc")
            }
            .disabled(!canCopyText)
            .accessibilityIdentifier("notes-row-copy-text-\(note.id)")
            if canCreateTextCopy {
                Button {
                    onCreateTextCopy()
                } label: {
                    Label("Создать текстовую копию", systemImage: "doc.badge.plus")
                }
                .accessibilityIdentifier("notes-row-create-text-copy-\(note.id)")
            }
        }
        .accessibilityLabel(note.displayTitle)
        .accessibilityIdentifier("note-row-\(note.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction(named: Text("Открыть в Заметках")) {
            onOpenInNotes()
        }
        .accessibilityAction(named: Text("Скопировать текст")) {
            if canCopyText { onCopyText() }
        }
    }

    private func highlighted(_ text: String) -> Text {
        var result = AttributedString()
        let ranges = NotesText.highlightRanges(in: text, query: query)
        guard !ranges.isEmpty else { return Text(text) }
        var cursor = text.startIndex
        for range in ranges {
            if cursor < range.lowerBound {
                result.append(AttributedString(String(text[cursor..<range.lowerBound])))
            }
            var match = AttributedString(String(text[range]))
            match.backgroundColor = Color.yellow.opacity(0.34)
            result.append(match)
            cursor = range.upperBound
        }
        if cursor < text.endIndex {
            result.append(AttributedString(String(text[cursor...])))
        }
        return Text(result)
    }

    private var background: Color {
        if selected { return Color.accentColor.opacity(0.13) }
        if hovering { return Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        return Color.clear
    }
}

// MARK: - Поповер «К задачам»

/// Поповер «К задачам» в читалке заметки: поиск задачи, привязка/отвязка,
/// показ ошибок модели и создание задачи из заметки.
private struct NotesTaskPicker: View {
    @ObservedObject var model: AvedoModel
    var note: AvedoNoteBody
    @Binding var isPresented: Bool
    @AvedoState private var query = ""

    private var trimmedTitle: String {
        note.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedText: String {
        note.plaintext.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canCreate: Bool {
        !trimmedTitle.isEmpty || !trimmedText.isEmpty
    }

    var body: some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cards = model.cards.filter {
            needle.isEmpty || $0.title.lowercased().contains(needle)
        }
        let linked = Set(model.linkedCards(for: note.id).map(\.id))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("К задачам")
                    .font(.headline)
                Spacer(minLength: 0)
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "xmark")
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Закрыть")
                .accessibilityIdentifier("notes-task-close")
            }
            TextField("Поиск по названию задач", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("notes-task-search")
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    if cards.isEmpty {
                        Text(needle.isEmpty ? "Задач нет" : "Задачи не найдены")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 6)
                            .accessibilityIdentifier("notes-task-empty")
                    } else {
                        ForEach(cards) { card in
                            taskRow(card, linked: linked.contains(card.id))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let notice = model.taskNoteNotice {
                Text(notice)
                    .font(.callout)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notes-task-notice")
            }
            Divider()
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Создать задачу из заметки") {
                    if model.createTask(fromNote: note) != nil {
                        isPresented = false
                    }
                }
                .buttonStyle(.bordered)
                .disabled(!canCreate)
                .help(canCreate
                    ? "Создать задачу с названием из заметки"
                    : "У заметки нет названия и текста — задачу не создать")
                .accessibilityIdentifier("notes-task-create")
            }
        }
        .padding(12)
        .frame(width: 420, height: 440)
    }

    private func taskRow(_ card: WorkCard, linked: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(card.title)
                    .lineLimit(1)
                Text(card.column.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if linked {
                Label("Связана", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemGreen))
                    .accessibilityIdentifier("notes-task-linked-\(card.id)")
                Button("Снять") {
                    model.unbindNote(card.id, noteID: note.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Снять связь заметки с задачей")
                .accessibilityIdentifier("notes-task-unbind-\(card.id)")
            } else {
                Button("Привязать") {
                    model.bindNote(card.id, note: note)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Привязать заметку к задаче")
                .accessibilityIdentifier("notes-task-bind-\(card.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notes-task-row-\(card.id)")
    }
}
