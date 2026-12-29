import AppKit
import DeskCore
import SwiftUI

enum ScreenClick {
    @MainActor
    static func choose(_ id: String, kind: ScreenKind, model: DeskModel) {
        let flags = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) {
            model.toggleScreen(id, kind: kind)
        } else if flags.contains(.shift) {
            model.extendScreen(id, kind: kind)
        } else {
            model.selectOnly(id, kind: kind)
        }
    }
}

struct TasksView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            remindersHeader
            HStack(spacing: 10) {
                Picker("Вид задач", selection: layout) {
                    ForEach(TaskLayout.allCases) { item in
                        Text(item.title)
                            .tag(item)
                            .accessibilityIdentifier("layout-\(item.rawValue)")
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 228)
                .accessibilityLabel("Вид задач")
                Spacer(minLength: 8)
                taskSearchField
                taskFilterMenu
            }
            .padding(.top, 2)
            .padding(.bottom, 10)
            if showsBulkSelectionBar {
                BulkSelectionBar(model: model)
            }
            if let note = model.bulkNote {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 6)
                    .accessibilityIdentifier("bulk-note")
            }
            switch model.place.taskLayout {
            case .board:
                GeometryReader { geometry in
                    let count = CGFloat(max(model.visibleColumns.count, 1))
                    let spacing: CGFloat = 12
                    let minColumn: CGFloat = 188
                    let contentWidth = max(
                        geometry.size.width,
                        count * minColumn + max(count - 1, 0) * spacing
                    )
                    ScrollView(.vertical) {
                        ScrollView(.horizontal) {
                            BoardView(model: model)
                                .frame(width: contentWidth, alignment: .topLeading)
                                .frame(
                                    minHeight: max(420, geometry.size.height - 2),
                                    alignment: .topLeading
                                )
                        }
                    }
                }
            case .matrix:
                MatrixView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .tree:
                TreeView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, DeskSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var layout: Binding<TaskLayout> {
        Binding(
            get: { model.place.taskLayout },
            set: { model.show(layout: $0) }
        )
    }

    private var taskSearchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Поиск задач", text: $model.query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("tasks-search")
            if !model.query.isEmpty {
                Button {
                    model.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Очистить поиск")
                .accessibilityIdentifier("tasks-search-clear")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 220, height: 26)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        )
    }

    private var taskFilterMenu: some View {
        Menu {
            Button {
                model.showClosed.toggle()
            } label: {
                Label(
                    model.showClosed ? "Скрыть закрытые" : "Показать закрытые",
                    systemImage: model.showClosed ? "checkmark" : "eye"
                )
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: 12))
                Text(verbatim: deskLocalized("Все задачи"))
                    .font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(
                Color(nsColor: .textBackgroundColor),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(model.showClosed ? "Скрыть колонку «Закрыты»" : "Показать колонку «Закрыты»")
        .accessibilityIdentifier("toggle-closed")
    }

    private var showsBulkSelectionBar: Bool {
        model.screenSelection.kind == .card && model.screenSelection.ids.count > 1
    }

    private var remindersNoticeIsError: Bool {
        switch model.remindersStatus {
        case .denied, .failed: true
        default: false
        }
    }

    private var remindersStatusText: String {
        switch model.remindersStatus {
        case .idle:
            return deskLocalized("Напоминания: не синхронизировано")
        case .syncing:
            return deskLocalized("Напоминания: синхронизация…")
        case .synced(let date):
            return deskLocalized("Напоминания: синхронизировано в \(date.formatted(date: .omitted, time: .shortened))")
        case .denied:
            return deskLocalized("Напоминания: нет доступа")
        case .failed:
            return deskLocalized("Напоминания: ошибка синхронизации")
        }
    }

    private var remindersDetail: String? {
        if let notice = model.remindersNotice, !notice.isEmpty { return notice }
        if case .failed = model.remindersStatus, let outcome = model.remindersOutcome, !outcome.isEmpty {
            return outcome.summary
        }
        return nil
    }

    @ViewBuilder
    private var remindersHeader: some View {
        if remindersNoticeIsError {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                VStack(alignment: .leading, spacing: 2) {
                    Text(remindersStatusText)
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .lineLimit(1)
                        .accessibilityIdentifier("tasks-reminders-status")
                    if let detail = remindersDetail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(Color(nsColor: .systemRed))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("tasks-reminders-notice")
                    }
                }
                Button("Повторить") {
                    model.syncReminders()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.remindersSyncing)
                .help("Повторить синхронизацию с «Напоминаниями»")
                .accessibilityIdentifier("tasks-reminders-retry")
                Spacer(minLength: 0)
                Menu {
                    Button("Синхронизировать сейчас") {
                        model.syncReminders()
                    }
                    .disabled(model.remindersSyncing)
                    .accessibilityIdentifier("tasks-reminders-sync-now")
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 18, height: 18)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Действия синхронизации с «Напоминаниями»")
                .accessibilityLabel("Синхронизация с Напоминаниями")
                .accessibilityIdentifier("tasks-reminders-menu")
            }
            .padding(.bottom, 8)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tasks-reminders-header")
        }
    }
}

struct BoardView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(model.visibleColumns) { column in
                BoardColumn(model: model, column: column)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct BoardColumn: View {
    @ObservedObject var model: DeskModel
    var column: WorkColumn
    @DeskState private var isAdding = false
    @DeskState private var newTitle = ""

    var body: some View {
        let cards = model.boardCards(in: column)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Circle()
                    .fill(taskColumnColor(column))
                    .frame(width: 7, height: 7)
                Text(verbatim: column.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text("\(cards.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                Button {
                    isAdding = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .help("Новая задача в колонке «\(column.title)»")
                .accessibilityLabel("Новая задача в колонке \(column.title)")
                .accessibilityIdentifier("board-add-\(column.rawValue)")
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
            if isAdding {
                InlineTaskAdder(
                    text: $newTitle,
                    identifier: "board-new-name-\(column.rawValue)",
                    onSubmit: submitNewTask,
                    onCancel: {
                        isAdding = false
                        newTitle = ""
                    }
                )
            }
            VStack(spacing: 8) {
                if cards.isEmpty {
                    Text(!model.hasQuery ? "Пусто" : "Нет задач по этому запросу")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                }
                ForEach(cards) { card in
                    CardButton(
                        model: model,
                        card: card,
                        selected: model.screenShowsChosen(card.id, kind: .card),
                        open: { model.open(card.id) },
                        choose: { ScreenClick.choose(card.id, kind: .card, model: model) }
                    )
                }
            }
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .top)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 420, maxHeight: .infinity, alignment: .top)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        )
        .dropZone { id in
            model.move(id, to: column)
        }
    }

    private func submitNewTask() {
        guard model.createTask(named: newTitle, column: column) != nil else { return }
        newTitle = ""
        isAdding = false
    }
}

struct CardButton: View {
    @ObservedObject var model: DeskModel
    var card: WorkCard
    var selected: Bool
    var open: () -> Void
    var choose: () -> Void

    var body: some View {
        CardFace(card: card, selected: selected)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { open() }
            .onTapGesture(count: 1) { choose() }
            .draggable(card.id)
            .contextMenu {
                Button("Открыть задачу") { open() }
                Divider()
                Button("Закрыть задачу") {
                    model.move(card.id, to: .done)
                }
                if card.column == .done {
                    Button("Вернуть в работу") {
                        model.move(card.id, to: .work)
                    }
                }
                Divider()
                Menu("Перенести в колонку") {
                    ForEach(WorkColumn.allCases) { column in
                        Button(column.title) {
                            model.move(card.id, to: column)
                        }
                    }
                }
                Menu("Квадрант") {
                    ForEach(model.quadrants) { quadrant in
                        Button(quadrant.title) {
                            model.setQuadrant(card.id, quadrant.id)
                        }
                    }
                }
            }
            .help("Двойной клик — открыть, правый клик — статус и квадрант")
            .accessibilityLabel(card.title)
            .accessibilityIdentifier("card-\(card.id)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct CardFace: View {
    var card: WorkCard
    var selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                Text(verbatim: card.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !card.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(verbatim: card.description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 23)
            }
            HStack(spacing: 6) {
                if let branch = card.branches.first {
                    metaChip(icon: "folder", text: branch.name)
                }
                if let who = card.who?.trimmingCharacters(in: .whitespacesAndNewlines), !who.isEmpty {
                    whoBadge(who)
                }
                if !card.letters.isEmpty {
                    countIcon("envelope", card.letters.count)
                }
                if !card.notes.isEmpty {
                    countIcon("note.text", card.notes.count)
                }
                if !card.artifacts.isEmpty {
                    countIcon("paperclip", card.artifacts.count)
                }
                if card.comments > 0 {
                    countIcon("bubble.left", card.comments)
                }
                Spacer(minLength: 4)
                quadrantBadge
            }
            .padding(.leading, 23)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 9, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    selected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.35),
                    lineWidth: selected ? 1.5 : 0.5
                )
        )
        .shadow(color: Color.black.opacity(0.04), radius: 1, x: 0, y: 1)
    }

    private var quadrantBadge: some View {
        let pair = quadrantColors(card.quadrant)
        return Text("Q\(card.quadrant)")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(pair.foreground)
            .padding(.horizontal, 5)
            .frame(height: 18)
            .background(pair.background, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private func metaChip(icon: String, text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10))
            Text(verbatim: text)
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .font(.system(size: 10.5))
        .padding(.horizontal, 6)
        .frame(height: 19)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        .frame(maxWidth: 135, alignment: .leading)
    }

    private func countIcon(_ symbol: String, _ count: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text("\(count)")
                .font(.system(size: 10.5))
        }
        .foregroundStyle(.tertiary)
    }

    private func whoBadge(_ who: String) -> some View {
        Text(verbatim: initials(who))
            .font(.system(size: 9.5, weight: .bold))
            .foregroundStyle(Color.accentColor)
            .frame(width: 17, height: 17)
            .background(Color.accentColor.opacity(0.13), in: Circle())
            .help(who)
    }

    private func initials(_ text: String) -> String {
        let parts = text.split(whereSeparator: { $0 == " " || $0 == "." }).filter { !$0.isEmpty }
        let letters = parts.prefix(2).compactMap { $0.first }.map(String.init).joined().uppercased()
        return letters.isEmpty ? String(text.prefix(1)).uppercased() : letters
    }
}

struct MatrixView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                QuadrantWell(model: model, quadrant: 1)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                QuadrantWell(model: model, quadrant: 2)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            HStack(alignment: .top, spacing: 12) {
                QuadrantWell(model: model, quadrant: 3)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                QuadrantWell(model: model, quadrant: 4)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct QuadrantWell: View {
    @ObservedObject var model: DeskModel
    var quadrant: Int
    @DeskState private var isAdding = false
    @DeskState private var newTitle = ""

    var body: some View {
        let cards = model.matrixCards(in: quadrant)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Text(verbatim: model.quadrantTitle(quadrant))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text("\(cards.count)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                Button {
                    isAdding = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 16, height: 16)
                }
                .buttonStyle(.borderless)
                .help("Новая задача в квадранте «\(model.quadrantTitle(quadrant))»")
                .accessibilityLabel("Новая задача в квадранте \(model.quadrantTitle(quadrant))")
                .accessibilityIdentifier("matrix-add-\(quadrant)")
            }
            .padding(.horizontal, 2)
            .padding(.top, 2)
            if isAdding {
                InlineTaskAdder(
                    text: $newTitle,
                    identifier: "matrix-new-name-\(quadrant)",
                    onSubmit: submitNewTask,
                    onCancel: {
                        isAdding = false
                        newTitle = ""
                    }
                )
            }
            VStack(alignment: .leading, spacing: 8) {
                if cards.isEmpty {
                    Text(!model.hasQuery ? "Пусто" : "Нет задач по этому запросу")
                        .font(.system(size: 12))
                        .foregroundStyle(.tertiary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                }
                ForEach(cards) { card in
                    CardButton(
                        model: model,
                        card: card,
                        selected: model.screenShowsChosen(card.id, kind: .card),
                        open: { model.open(card.id) },
                        choose: { ScreenClick.choose(card.id, kind: .card, model: model) }
                    )
                }
            }
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.5)
        )
        .dropZone { id in
            model.setQuadrant(id, quadrant)
        }
    }

    private func submitNewTask() {
        guard model.createTask(named: newTitle, quadrant: quadrant) != nil else { return }
        newTitle = ""
        isAdding = false
    }
}

struct TreeView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var addingParentID: String?
    @DeskState private var newTitle = ""
    @DeskState private var newRootTitle = ""
    @DeskState private var newParentID: String?
    @DeskState private var deleting: TreeDeleteTarget?

    var body: some View {
        let rows = model.treeRows()
        VStack(alignment: .leading, spacing: 0) {
            treeAddRow
            Divider()
            treeHeader
            Divider()
            if rows.isEmpty {
                if !model.hasQuery {
                    DeskPlaceholder(
                        title: "В дереве пусто",
                        systemImage: "list.bullet.indent"
                    )
                } else {
                    Text("Нет задач по этому запросу")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row in
                            if addingParentID == row.id {
                                InlineTaskAdder(
                                    text: $newTitle,
                                    identifier: "tree-subtask-name-\(row.id)",
                                    onSubmit: { submitSubtask(of: row.id) },
                                    onCancel: {
                                        addingParentID = nil
                                        newTitle = ""
                                    }
                                )
                                .padding(.leading, CGFloat(row.depth + 1) * 16 + 32)
                                .padding(.trailing, 12)
                                .padding(.vertical, 4)
                            }
                            TreeLine(
                                model: model,
                                row: row,
                                selected: model.screenShowsChosen(row.id, kind: .card),
                                toggle: { model.toggleExpanded(row.id) },
                                choose: { ScreenClick.choose(row.id, kind: .card, model: model) },
                                open: { model.open(row.id) },
                                addSubtask: {
                                    model.expandTreeCard(row.id)
                                    addingParentID = row.id
                                    newTitle = ""
                                },
                                askDelete: {
                                    deleting = TreeDeleteTarget(id: row.id, title: row.card.title)
                                }
                            )
                            Divider()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(
            Color(nsColor: .controlBackgroundColor),
            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .confirmationDialog(
            deleting.map { "Удалить «\($0.title)»?" } ?? "",
            isPresented: Binding(
                get: { deleting != nil },
                set: { if !$0 { deleting = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Удалить", role: .destructive) {
                if let target = deleting {
                    model.deleteTask(target.id)
                }
                deleting = nil
            }
            Button("Оставить", role: .cancel) {
                deleting = nil
            }
            .keyboardShortcut(.cancelAction)
        } message: {
            Text("Задача исчезнет, её подзадачи останутся в дереве.")
        }
    }

    private var treeAddRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 14)
            TextField("Новая задача…", text: $newRootTitle)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityIdentifier("tree-new-name")
                .onSubmit { submitRootTask() }
            if !newRootTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Добавить") {
                    submitRootTask()
                }
                .buttonStyle(.borderless)
                .font(.system(size: 12))
                .accessibilityIdentifier("tree-create")
            }
            Menu {
                Button("Нет") {
                    newParentID = nil
                }
                ForEach(model.parentChoices()) { destination in
                    Button(destination.title) {
                        newParentID = destination.id
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: newParentLabel)
                        .font(.system(size: 12))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .accessibilityIdentifier("tree-new-parent")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 36)
    }

    private var newParentLabel: String {
        guard let id = newParentID else { return deskLocalized("Родитель: нет") }
        let title = model.parentChoices().first { $0.id == id }?.title ?? ""
        return title.isEmpty ? deskLocalized("Родитель: выбран") : "\(deskLocalized("Родитель")): \(title)"
    }

    private func submitRootTask() {
        let title = newRootTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if let parentID = newParentID {
            guard model.createSubtask(of: parentID, named: title) != nil else { return }
        } else {
            guard model.createTask(named: title) != nil else { return }
        }
        newRootTitle = ""
    }

    private func submitSubtask(of parentID: String) {
        guard model.createSubtask(of: parentID, named: newTitle) != nil else { return }
        newTitle = ""
        addingParentID = nil
    }

    private var treeHeader: some View {
        HStack(spacing: 10) {
            Text("Задача")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Проект")
                .frame(width: 120, alignment: .leading)
            Text("Ответственный")
                .frame(width: 110, alignment: .leading)
            Text("Статус")
                .frame(width: 130, alignment: .leading)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 12)
        .frame(height: 30)
    }
}

private struct TreeDeleteTarget: Identifiable {
    var id: String
    var title: String
}

private struct TreeLine: View {
    @ObservedObject var model: DeskModel
    var row: TreeRow
    var selected: Bool
    var toggle: () -> Void
    var choose: () -> Void
    var open: () -> Void
    var addSubtask: () -> Void
    var askDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                if row.hasChildren {
                    Button {
                        toggle()
                    } label: {
                        Image(systemName: row.isOpen ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .frame(width: 14, height: 14)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(row.isOpen ? "Свернуть \(row.card.title)" : "Развернуть \(row.card.title)")
                } else {
                    Color.clear.frame(width: 14, height: 14)
                }
                Image(systemName: row.card.column == .done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                Text(verbatim: row.card.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .help(row.card.title)
                if !row.card.letters.isEmpty {
                    countIcon("envelope", row.card.letters.count)
                }
                if !row.card.notes.isEmpty {
                    countIcon("note.text", row.card.notes.count)
                }
                if !row.card.artifacts.isEmpty {
                    countIcon("paperclip", row.card.artifacts.count)
                }
                if row.card.comments > 0 {
                    countIcon("bubble.left", row.card.comments)
                }
            }
            .padding(.leading, CGFloat(row.depth) * 21)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(verbatim: row.card.branches.first?.name ?? "—")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 120, alignment: .leading)

            Text(verbatim: row.card.who ?? "—")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 110, alignment: .leading)

            HStack(spacing: 5) {
                Circle()
                    .fill(taskColumnColor(row.card.column))
                    .frame(width: 6, height: 6)
                Text(verbatim: row.card.column.title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 130, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 38)
        .background(selected ? Color.accentColor.opacity(0.13) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { open() }
        .onTapGesture(count: 1) { choose() }
        .contextMenu {
            Button("Открыть задачу") { open() }
            Divider()
            Button("Добавить подзадачу") { addSubtask() }
            Button("В корень") {
                model.setTreeParent(row.id, to: nil)
            }
            .disabled(row.card.parentID == nil)
            Menu("Родитель") {
                ForEach(model.treeDestinations(for: row.id)) { destination in
                    Button(destination.title) {
                        model.setTreeParent(row.id, to: destination.id)
                    }
                }
            }
            Divider()
            Button("Удалить") { askDelete() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tree-\(row.id)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func countIcon(_ symbol: String, _ count: Int) -> some View {
        HStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 10))
            Text("\(count)")
                .font(.system(size: 10.5))
        }
        .foregroundStyle(.tertiary)
    }
}

private func taskColumnColor(_ column: WorkColumn) -> Color {
    switch column {
    case .new: Color(nsColor: .secondaryLabelColor)
    case .back: Color(nsColor: .systemOrange)
    case .work: Color(nsColor: .systemGreen)
    case .wait: Color(nsColor: .systemBlue)
    case .done: Color(nsColor: .tertiaryLabelColor)
    }
}

private func quadrantColors(_ quadrant: Int) -> (foreground: Color, background: Color) {
    switch quadrant {
    case 1:
        (Color(nsColor: .systemOrange), Color(nsColor: .systemOrange).opacity(0.12))
    case 2:
        (Color(nsColor: .systemPurple), Color(nsColor: .systemPurple).opacity(0.12))
    case 3:
        (Color(nsColor: .systemTeal), Color(nsColor: .systemTeal).opacity(0.11))
    default:
        (Color(nsColor: .secondaryLabelColor), Color.primary.opacity(0.05))
    }
}

struct BulkSelectionBar: View {
    @ObservedObject var model: DeskModel
    @DeskState private var confirmDelete = false

    var body: some View {
        let count = selectedIDs.count
        if count > 1 {
            HStack(spacing: 8) {
                Text("Выбрано: \(count)")
                    .font(.callout)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .monospacedDigit()
                    .accessibilityIdentifier("bulk-count")

                Menu("Статус") {
                    ForEach(WorkColumn.allCases) { column in
                        Button(column.title) {
                            model.moveSelection(to: column)
                        }
                        .accessibilityIdentifier("bulk-column-\(column.rawValue)")
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("bulk-status")

                Menu("Квадрант") {
                    ForEach(model.quadrants) { quadrant in
                        Button(quadrant.title) {
                            model.setSelectionQuadrant(quadrant.id)
                        }
                        .help(quadrant.title)
                        .accessibilityLabel(quadrant.title)
                        .accessibilityIdentifier("bulk-quadrant-\(quadrant.id)")
                    }
                }
                .fixedSize()
                .accessibilityIdentifier("bulk-quadrant")

                if model.isTreeScreen {
                    Menu("Родитель") {
                        Button("Корень") {
                            model.moveSelection(toParent: nil)
                        }
                        .accessibilityIdentifier("bulk-parent-root")
                        ForEach(model.parentChoices()) { destination in
                            Button(destination.title) {
                                model.moveSelection(toParent: destination.id)
                            }
                        }
                    }
                    .fixedSize()
                    .accessibilityIdentifier("bulk-parent")
                }

                Spacer(minLength: 8)

                if model.isTreeScreen {
                    Button {
                        model.setSelectionExpanded(true)
                    } label: {
                        Image(systemName: "chevron.down")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .help("Развернуть выбранные задачи")
                    .accessibilityLabel("Развернуть выбранные задачи")
                    .accessibilityIdentifier("bulk-expand")

                    Button {
                        model.setSelectionExpanded(false)
                    } label: {
                        Image(systemName: "chevron.right")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .help("Свернуть выбранные задачи")
                    .accessibilityLabel("Свернуть выбранные задачи")
                    .accessibilityIdentifier("bulk-collapse")

                    Button {
                        model.requestSelectionDelete()
                        confirmDelete = !model.pendingDeletion.isEmpty
                    } label: {
                        Image(systemName: "trash")
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .help("Удалить выбранные задачи")
                    .accessibilityLabel("Удалить выбранные задачи")
                    .accessibilityIdentifier("bulk-delete")
                    .confirmationDialog(
                        deletionTitle(model.pendingDeletion.count),
                        isPresented: $confirmDelete,
                        titleVisibility: .visible
                    ) {
                        Button("Удалить", role: .destructive) {
                            model.confirmSelectionDelete()
                        }
                        Button("Оставить", role: .cancel) {
                            model.cancelSelectionDelete()
                        }
                        .keyboardShortcut(.cancelAction)
                    } message: {
                        Text("Задачи исчезнут, их подзадачи останутся в дереве.")
                    }
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("bulk-selection-bar")
        }
    }

    private var selectedIDs: [String] {
        model.screenSelection.kind == .card ? model.screenSelection.ids : []
    }

    private func deletionTitle(_ count: Int) -> String {
        "Удалить \(Plural.tasks(count))?"
    }
}
