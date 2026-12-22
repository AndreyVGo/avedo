import AppKit
import Combine
import DeskCore
import SwiftUI

struct NotesView: View {
    @ObservedObject var model: DeskModel
    @State private var query = ""
    @State private var debouncedQuery = ""
    @State private var selectedNodeID: String
    @State private var expanded: Set<String> = ["companiesGroup", "projectsGroup"]
    @State private var readerOpen = false
    @State private var activeSheet: NotesSheet?
    @State private var createEntity: NotesWikiNode?
    @State private var createSaving = false
    @State private var newTitle = ""
    @State private var newBody = ""
    @State private var newFolderID: String?
    @State private var editID: String?
    @State private var editTitle = ""
    @State private var editBody = ""
    @State private var editSaving = false
    @State private var deleteID: String?
    @State private var showsDeleteConfirm = false
    @State private var moveNoteID: String?
    @State private var moveFolderID = ""
    @State private var newFolderName = ""
    @State private var newFolderAccount = ""
    @State private var folderSaving = false
    @State private var showsTaskPicker = false

    private enum NotesSheet: String, Identifiable {
        case create
        case edit
        case move
        case folder
        var id: String { rawValue }
    }

    @MainActor
    init(model: DeskModel, initialNodeID: String = "all") {
        self.model = model
        _selectedNodeID = State(initialValue: initialNodeID)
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
        _expanded = State(initialValue: initialExpanded)
        let reading = model.notesSelectedID != nil && model.notesNote?.id == model.notesSelectedID
        _readerOpen = State(initialValue: reading)
    }

    var body: some View {
        Group {
            switch model.notesLink {
            case .notConnected:
                disconnected
            case .connected(let picture):
                connected(picture)
            }
        }
        .onDisappear {
            model.flushNotesIndex()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.flushNotesIndex()
        }
    }

    // MARK: - Доступ

    private var disconnected: some View {
        VStack(spacing: 12) {
            ContentUnavailableView {
                Text(model.notesHasStore ? "Заметки не прочитаны" : "Заметки не подключены")
            } description: {
                Text(disconnectedHint)
            }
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
            return "\(notice) Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Заметки."
        }
        return "Заметки читаются через Apple Events. Разрешите Avedo доступ к «Заметкам»: Системные настройки → Конфиденциальность и безопасность → Автоматизация → Avedo → Заметки."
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
                HStack(alignment: .top, spacing: 0) {
                    sidebar
                        .frame(width: 208)
                    Divider()
                    rightPane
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
            Text("Локальный индекс; заметки читаются через Apple Events (доступ: Автоматизация → Avedo → Заметки).")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .accessibilityIdentifier("notes-index-note")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: query) {
            if query == debouncedQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            debouncedQuery = query
        }
        .onAppear {
            model.loadNotes()
            expandAncestors(of: selectedNodeID)
            if !readerOpen, let id = model.notesSelectedID, model.notesNote?.id == id {
                readerOpen = true
            }
        }
        .onChange(of: model.notesSelectedID) { _, value in
            if value == nil {
                readerOpen = false
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .create:
                createSheet
            case .edit:
                editSheet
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
                            readerOpen = false
                        }
                    }
                }
            }
            Button("Отмена", role: .cancel) {
                deleteID = nil
            }
        } message: {
            Text("Удалить заметку? Она попадёт в „Недавно удалённые“ в Заметках")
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

    // MARK: - Левая колонка: поиск и wiki-дерево

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                searchField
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
                Menu {
                    Button("Новая папка…") {
                        openNewFolder()
                    }
                    .accessibilityIdentifier("notes-new-folder")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Действия с папками")
                .accessibilityLabel("Действия с папками")
                .accessibilityIdentifier("notes-menu")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            Divider()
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
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("notes-tree")
        }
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

    private struct TreeRowItem: Identifiable {
        let node: NotesWikiNode
        let depth: Int
        let expanded: Bool
        var id: String { node.id }
    }

    private var visibleTreeRows: [TreeRowItem] {
        let roots = filteredTree(model.notesWikiTree)
        var result: [TreeRowItem] = []
        let searching = isSearching
        func append(_ nodes: [NotesWikiNode], depth: Int) {
            for node in nodes {
                let hasChildren = !node.children.isEmpty
                let isExpanded = hasChildren && (searching || expanded.contains(node.id))
                result.append(TreeRowItem(node: node, depth: depth, expanded: isExpanded))
                if isExpanded {
                    append(node.children, depth: depth + 1)
                }
            }
        }
        append(roots, depth: 0)
        return result
    }

    /// Фильтр дерева по названию узлов без чтения тел: совпавшие узлы и их предки.
    private func filteredTree(_ nodes: [NotesWikiNode]) -> [NotesWikiNode] {
        let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return nodes }
        var result: [NotesWikiNode] = []
        for node in nodes {
            let kids = filteredTree(node.children)
            let selfMatch = node.title.lowercased().contains(needle)
            if selfMatch || !kids.isEmpty {
                var copy = node
                copy.children = kids
                result.append(copy)
            }
        }
        return result
    }

    private func treeCount(for node: NotesWikiNode) -> Int {
        node.kind.isEntity ? node.noteCount : node.totalCount
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) {
            expanded.remove(id)
        } else {
            expanded.insert(id)
        }
    }

    private func selectNode(_ id: String) {
        selectedNodeID = id
        readerOpen = false
        if !query.isEmpty { query = "" }
        if !debouncedQuery.isEmpty { debouncedQuery = "" }
        expandAncestors(of: id)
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

    // MARK: - Правая колонка

    @ViewBuilder
    private var rightPane: some View {
        if readerOpen, model.notesSelectedID != nil {
            readerPane
        } else if isSearching {
            searchResultsPane
        } else {
            nodePane
        }
    }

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

    private var nodePane: some View {
        let node = currentNode
        let notes = model.notes(in: node)
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                breadcrumbs(node)
                nodeHeader(node, notesCount: notes.count)
                if node.kind.isEntity, !node.children.isEmpty {
                    nestedSections(node.children)
                }
                Divider()
                if notes.isEmpty {
                    emptyNodeState(node)
                } else {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(notes) { note in
                            NotesNoteRow(
                                note: note,
                                meta: noteMeta(note, detailed: false),
                                selected: model.notesSelectedID == note.id
                            ) {
                                openNote(note.id)
                            }
                        }
                    }
                    .accessibilityIdentifier("notes-list")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .accessibilityIdentifier("notes-content")
    }

    private func breadcrumbs(_ node: NotesWikiNode) -> some View {
        let chain = nodeChain(node)
        return HStack(spacing: 4) {
            ForEach(chain.indices, id: \.self) { index in
                let item = chain[index]
                if index > 0 {
                    Image(systemName: "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                if index == chain.count - 1 {
                    Text(item.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } else {
                    Button {
                        selectNode(item.id)
                    } label: {
                        Text(item.title)
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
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

    private func nodeHeader(_ node: NotesWikiNode, notesCount: Int) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon(for: node))
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(node.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notes-entity-title")
                Text(headerSubtitle(node, notesCount: notesCount))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if node.kind.isEntity {
                Button {
                    startCreate(in: node)
                } label: {
                    Label("Новая заметка", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Создать заметку в «\(node.title)»")
                .accessibilityLabel("Новая заметка")
                .accessibilityIdentifier("notes-create")
            }
        }
    }

    private func nestedSections(_ children: [NotesWikiNode]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Вложенные разделы")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(children) { child in
                    Button {
                        selectNode(child.id)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: icon(for: child))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 16)
                            Text(child.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text("\(child.totalCount)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 6)
                        .frame(height: 24)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notes-child-\(child.id)")
                }
            }
        }
    }

    @ViewBuilder
    private func emptyNodeState(_ node: NotesWikiNode) -> some View {
        if node.kind.isEntity {
            ContentUnavailableView {
                Text("Заметок пока нет")
            } description: {
                Text("Папка в «Заметках» создастся при первой заметке.")
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .accessibilityIdentifier("notes-empty")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("Заметок нет")
                    .foregroundStyle(.secondary)
                if model.notesIndexEntries.isEmpty {
                    Text("Нет проиндексированных заметок — откройте заметку, чтобы искать по тексту.")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("notes-empty")
        }
    }

    // MARK: - Глобальный поиск

    private var searchResultsPane: some View {
        let needle = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = model.searchNotes(query: debouncedQuery, folderID: nil)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Поиск: \(needle)")
                    .font(.headline)
                    .lineLimit(1)
                    .accessibilityIdentifier("notes-search-title")
                Text("Найдено: \(results.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("notes-search-count")
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
            Divider()
            if results.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ничего не найдено")
                        .foregroundStyle(.secondary)
                    if model.notesIndexEntries.isEmpty {
                        Text("Нет проиндексированных заметок — откройте заметку, чтобы искать по тексту.")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("notes-empty")
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(results) { note in
                            NotesNoteRow(
                                note: note,
                                meta: noteMeta(note, detailed: true),
                                selected: model.notesSelectedID == note.id
                            ) {
                                openNote(note.id)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityIdentifier("notes-list")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("notes-search-results")
    }

    private func openNote(_ id: String) {
        model.openNote(id)
        readerOpen = true
    }

    private func noteMeta(_ note: DeskNoteSummary, detailed: Bool) -> String {
        var parts: [String] = []
        let location = detailed ? (entityPath(forFolderID: note.folderID) ?? note.folderName) : note.folderName
        if !location.isEmpty { parts.append(location) }
        if note.modified > 0 {
            parts.append(Date(timeIntervalSince1970: note.modified).formatted(DeskDateText.dateTime))
        }
        if model.notesIndexEntries[note.id] != nil { parts.append("в индексе") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Читалка

    @ViewBuilder
    private var readerPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            readerTopBar
            Divider()
            if model.notesNoteLoading {
                ProgressView("Чтение заметки…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let body = model.notesNote, body.id == model.notesSelectedID {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(body.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Без названия" : body.title)
                            .font(.title2.weight(.semibold))
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("notes-note-title")
                        if let summary = body.summary ?? summary(for: body.id) {
                            Text(detailMeta(summary, attachments: body.attachments))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("notes-note-meta")
                        }
                        readerActions(body)
                        linkedTasksRow(body)
                        attachmentsBlock(body)
                        Divider()
                        Text(body.plaintext.isEmpty ? "Пустая заметка" : body.plaintext)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("notes-body")
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            } else {
                ContentUnavailableView {
                    Text("Заметка не открыта")
                } description: {
                    Text("Вернитесь к списку и выберите заметку ещё раз.")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("notes-no-selection")
            }
        }
        .accessibilityIdentifier("notes-reader")
    }

    private var readerTopBar: some View {
        HStack(spacing: 8) {
            Button {
                readerOpen = false
            } label: {
                Label("К списку", systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Вернуться к списку заметок")
            .accessibilityLabel("К списку")
            .accessibilityIdentifier("notes-back")
            Text(readerContext)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(readerContext)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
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
    private func readerActions(_ body: DeskNoteBody) -> some View {
        let locked = isProtected(body)
        let canMove = hasMoveDestinations(for: body)
        HStack(spacing: 8) {
            Button {
                startEditing(body)
            } label: {
                Image(systemName: "pencil")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.bordered)
            .disabled(locked || model.notesNoteLoading)
            .help(locked ? "Защищённую паролем заметку изменить нельзя" : "Редактировать заголовок и текст")
            .accessibilityLabel("Редактировать")
            .accessibilityIdentifier("notes-edit")
            Button {
                presentMove(body)
            } label: {
                Image(systemName: "folder")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.bordered)
            .disabled(locked || !canMove || model.notesNoteLoading)
            .help(locked ? "Защищённую паролем заметку переместить нельзя" : "Переместить заметку в сущность или папку")
            .accessibilityLabel("Переместить")
            .accessibilityIdentifier("notes-move")
            Button {
                deleteID = body.id
                showsDeleteConfirm = true
            } label: {
                Image(systemName: "trash")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.bordered)
            .disabled(locked || model.notesNoteLoading)
            .help(locked ? "Защищённую паролем заметку удалить нельзя" : "Удалить заметку")
            .accessibilityLabel("Удалить")
            .accessibilityIdentifier("notes-delete")
            Button {
                model.taskNoteNotice = nil
                showsTaskPicker.toggle()
            } label: {
                Image(systemName: "checklist")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.bordered)
            .help("Привязать заметку к задаче или создать задачу из заметки")
            .accessibilityLabel("К задачам")
            .accessibilityIdentifier("notes-to-tasks")
            .popover(isPresented: $showsTaskPicker, arrowEdge: .bottom) {
                NotesTaskPicker(model: model, note: body, isPresented: $showsTaskPicker)
            }
            Spacer(minLength: 0)
            Button {
                model.showNoteInApp(body.id)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.bordered)
            .help("Открыть в Заметках")
            .accessibilityLabel("Открыть в Заметках")
            .accessibilityIdentifier("notes-open-in-app")
        }
    }

    @ViewBuilder
    private func linkedTasksRow(_ body: DeskNoteBody) -> some View {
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-linked-tasks-row")
        }
    }

    @ViewBuilder
    private func attachmentsBlock(_ body: DeskNoteBody) -> some View {
        if body.attachments > 0 {
            let items = body.attachmentItems
            let count = max(body.attachments, items.count)
            let locked = isProtected(body)
            VStack(alignment: .leading, spacing: 6) {
                Text("Вложения (\(count))")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                if locked {
                    Text("Список вложений защищённой паролем заметки не показывается.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if items.isEmpty {
                    Text("Список вложений появится после открытия заметки в «Заметках».")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                            attachmentRow(item, index: index + 1)
                        }
                    }
                }
                Text("Файлы вложений открываются в приложении «Заметки».")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("notes-attachments")
        }
    }

    @ViewBuilder
    private func attachmentRow(_ item: DeskNoteAttachment, index: Int) -> some View {
        let trimmedName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let display = trimmedName.isEmpty ? "Вложение \(index)" : trimmedName
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "paperclip")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(display)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let caption = attachmentCaption(item) {
                    Text(caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
        }
        .help(attachmentHelp(item, display: display))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("note-attachment-\(index)")
    }

    private func attachmentCaption(_ item: DeskNoteAttachment) -> String? {
        if let type = item.contentType?.trimmingCharacters(in: .whitespacesAndNewlines), !type.isEmpty {
            return type
        }
        if let identifier = item.contentIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !identifier.isEmpty {
            return identifier
        }
        return nil
    }

    private func attachmentHelp(_ item: DeskNoteAttachment, display: String) -> String {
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
            Text("\(card.id) · \(card.title)")
                .lineLimit(1)
        }
        .buttonStyle(.link)
        .help("Открыть задачу \(card.id)")
        .accessibilityIdentifier("notes-linked-task-\(card.id)")
    }

    private func isProtected(_ body: DeskNoteBody) -> Bool {
        if body.summary?.protected == true { return true }
        return model.notesIndexEntries[body.id]?.protected == true
    }

    private func hasMoveDestinations(for body: DeskNoteBody) -> Bool {
        let current = (body.summary ?? summary(for: body.id))?.folderID ?? ""
        let folders = model.notesFolders.contains { $0.id != current }
        let entities = !moveEntities(excludingFolderID: current).isEmpty
        return folders || entities
    }

    private func detailMeta(_ summary: DeskNoteSummary, attachments: Int) -> String {
        var parts: [String] = []
        if !summary.folderName.isEmpty { parts.append(summary.folderName) }
        if summary.modified > 0 {
            parts.append("изменена " + Date(timeIntervalSince1970: summary.modified).formatted(DeskDateText.dateTime))
        }
        if attachments > 0 { parts.append("вложений: \(attachments)") }
        return parts.joined(separator: " · ")
    }

    private func startEditing(_ body: DeskNoteBody) {
        editID = body.id
        editTitle = body.title
        editBody = body.plaintext
        editSaving = false
        activeSheet = .edit
    }

    private func saveEdit() {
        guard let id = editID ?? model.notesNote?.id else { return }
        editSaving = true
        let body = editBody
        model.updateNote(id: id, title: editTitle, body: body) { ok in
            editSaving = false
            if ok {
                activeSheet = nil
            }
        }
    }

    // MARK: - Перемещение

    private struct MoveEntityOption: Identifiable {
        let node: NotesWikiNode
        let path: String
        var id: String { node.id }
    }

    private func presentMove(_ body: DeskNoteBody) {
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
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    if !entities.isEmpty {
                        Text("Сущности")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(entities) { option in
                            Button {
                                activeSheet = nil
                                model.moveNote(id: noteID, to: option.node)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: icon(for: option.node))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(option.node.title)
                                            .lineLimit(1)
                                        Text(option.path)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("notes-move-entity-\(option.node.id)")
                        }
                    }
                    if !folders.isEmpty {
                        Text("Папки «Заметок»")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.top, entities.isEmpty ? 0 : 8)
                        ForEach(folders) { folder in
                            Button {
                                activeSheet = nil
                                model.moveNote(id: noteID, folderID: folder.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "folder")
                                        .foregroundStyle(.secondary)
                                        .frame(width: 18)
                                    Text(folderLabel(folder))
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("notes-move-folder-\(folder.id)")
                        }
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

    private func startCreate(in node: NotesWikiNode) {
        selectedNodeID = node.id
        readerOpen = false
        expandAncestors(of: node.id)
        createEntity = node
        createSaving = false
        newTitle = ""
        newBody = ""
        newFolderID = nil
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
        ContentUnavailableView {
            Text("Заметок нет")
        } description: {
            Text("В «Заметках» пока нет папок и заметок или доступ ещё не выдан.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("notes-empty-all")
    }

    private var createSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Новая заметка")
                .font(.headline)
            if let entity = createEntity {
                HStack(spacing: 6) {
                    Image(systemName: icon(for: entity))
                        .foregroundStyle(.secondary)
                    Text(entity.title)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("notes-create-target")
            }
            TextField("Заголовок", text: $newTitle)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("notes-create-title")
            TextEditor(text: $newBody)
                .font(.body)
                .frame(minHeight: 180)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .accessibilityIdentifier("notes-create-body")
            if createEntity == nil {
                Picker("Папка", selection: $newFolderID) {
                    Text("Папка по умолчанию").tag(String?.none)
                    ForEach(model.notesFolders) { folder in
                        Text(folderLabel(folder)).tag(String?.some(folder.id))
                    }
                }
                .accessibilityIdentifier("notes-create-folder")
            } else {
                Text("Заметка появится в папке «\(createEntity?.title ?? "")». Папка в «Заметках» создастся при необходимости.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notes-create-hint")
            }
            HStack {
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
        .frame(width: 460, height: 400)
    }

    private func submitCreate() {
        if let entity = createEntity {
            createSaving = true
            let title = newTitle
            let body = newBody
            model.createNote(in: entity, title: title, body: body) { summary in
                createSaving = false
                activeSheet = nil
                if summary != nil {
                    selectedNodeID = entity.id
                    expandAncestors(of: entity.id)
                    readerOpen = true
                }
            }
        } else {
            model.createNote(title: newTitle, body: newBody, folderID: newFolderID)
            activeSheet = nil
        }
    }

    private var editSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Редактирование заметки")
                .font(.headline)
            TextField("Заголовок", text: $editTitle)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("notes-edit-title")
            TextEditor(text: $editBody)
                .font(.body)
                .frame(minHeight: 220)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                .accessibilityIdentifier("notes-edit-body")
            Text("Текст сохраняется простым текстом. Если текст не менялся, оформление и вложения заметки сохранятся.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("notes-edit-note")
            HStack {
                Spacer(minLength: 0)
                Button("Отмена") {
                    editSaving = false
                    activeSheet = nil
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("notes-edit-cancel")
                Button("Сохранить") {
                    saveEdit()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(editSaving || editTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("notes-save")
            }
        }
        .padding(18)
        .frame(width: 520, height: 460)
    }

    private var newFolderSheet: some View {
        let accounts = noteAccounts
        return VStack(alignment: .leading, spacing: 12) {
            Text("Новая папка")
                .font(.headline)
            TextField("Название папки", text: $newFolderName)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("notes-new-folder-name")
            if !accounts.isEmpty {
                Picker("Аккаунт", selection: $newFolderAccount) {
                    ForEach(accounts, id: \.self) { account in
                        Text(account).tag(account)
                    }
                }
                .accessibilityIdentifier("notes-new-folder-account")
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

    private func folderLabel(_ folder: DeskNoteFolder) -> String {
        folder.account.isEmpty ? folder.name : "\(folder.account) · \(folder.name)"
    }

    private func summary(for id: String) -> DeskNoteSummary? {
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
            return "Все заметки"
        case .unlinked:
            return "Без привязки"
        case .otherFolders:
            return "Другие папки Notes"
        case .otherFolder:
            return "Папка «Заметок»"
        case .companiesGroup, .projectsGroup, .contractsGroup, .orphanContractsGroup:
            return "Раздел"
        case .company:
            return "Компания"
        case .contract:
            return "Договор"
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
            return "Проект"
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
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 3) {
            if hasChildren {
                Button(action: onToggle) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 14, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isExpanded ? "Свернуть" : "Развернуть")
                .accessibilityIdentifier("notes-tree-toggle-\(node.id)")
            } else {
                Color.clear
                    .frame(width: 14, height: 26)
            }
            Button(action: onSelect) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary)
                        .frame(width: 15)
                    Text(node.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.white : Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 2)
                    Text("\(count)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                }
                .padding(.trailing, 5)
                .frame(height: 26)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(background, in: RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(node.title), \(count)")
            .accessibilityIdentifier("notes-tree-node-\(node.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
        .padding(.leading, CGFloat(min(depth, 6)) * 10)
        .onHover { hovering = $0 }
    }

    private var background: Color {
        if isSelected { return Color(nsColor: .selectedContentBackgroundColor) }
        if hovering { return Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        return Color.clear
    }
}

// MARK: - Строка заметки

private struct NotesNoteRow: View {
    let note: DeskNoteSummary
    let meta: String
    let selected: Bool
    let onOpen: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 2) {
                Text(note.displayTitle)
                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.white : Color(nsColor: .labelColor))
                    .lineLimit(1)
                if !meta.isEmpty {
                    Text(meta)
                        .font(.caption)
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                        .lineLimit(2)
                }
                if note.protected {
                    Label("Защищена паролем", systemImage: "lock")
                        .font(.caption2)
                        .foregroundStyle(selected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(note.displayTitle)
        .accessibilityIdentifier("note-row-\(note.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var background: Color {
        if selected { return Color(nsColor: .selectedContentBackgroundColor) }
        if hovering { return Color(nsColor: .unemphasizedSelectedContentBackgroundColor) }
        return Color.clear
    }
}

// MARK: - Поповер «К задачам»

/// Поповер «К задачам» в читалке заметки: поиск задачи, привязка/отвязка,
/// показ ошибок модели и создание задачи из заметки.
private struct NotesTaskPicker: View {
    @ObservedObject var model: DeskModel
    var note: DeskNoteBody
    @Binding var isPresented: Bool
    @State private var query = ""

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
            Text("К задачам")
                .font(.headline)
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
                Spacer(minLength: 0)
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
                HStack(spacing: 6) {
                    Text(card.id)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Text(card.column.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if linked {
                Label("Связана", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("notes-task-linked-\(card.id)")
                Button("Снять") {
                    model.unbindNote(card.id, noteID: note.id)
                }
                .buttonStyle(.bordered)
                .help("Снять связь заметки с задачей")
                .accessibilityIdentifier("notes-task-unbind-\(card.id)")
            } else {
                Button("Привязать") {
                    model.bindNote(card.id, note: note)
                }
                .buttonStyle(.bordered)
                .help("Привязать заметку к задаче")
                .accessibilityIdentifier("notes-task-bind-\(card.id)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("notes-task-row-\(card.id)")
    }
}
