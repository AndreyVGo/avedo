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
        VStack(alignment: .leading, spacing: 10) {
            remindersHeader
            if showsBulkSelectionBar {
                BulkSelectionBar(model: model)
            }
            if let note = model.bulkNote {
                Text(note)
                    .font(.callout)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("bulk-note")
            }
            switch model.place.taskLayout {
            case .board:
                GeometryReader { geometry in
                    let count = CGFloat(max(model.visibleColumns.count, 1))
                    let spacing: CGFloat = 12
                    let minColumn: CGFloat = 220
                    let contentWidth = max(
                        geometry.size.width,
                        count * minColumn + max(count - 1, 0) * spacing
                    )
                    ScrollView(.vertical) {
                        ScrollView(.horizontal) {
                            BoardView(model: model)
                                .frame(width: contentWidth, alignment: .topLeading)
                        }
                    }
                }
            case .matrix:
                VStack(alignment: .leading, spacing: 0) {
                    MatrixView(model: model)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            case .tree:
                TreeView(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("tasks-reminders-header")
        }
    }
}

struct BoardView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(model.visibleColumns) { column in
                    BoardColumn(model: model, column: column)
                        .frame(maxWidth: .infinity, alignment: .top)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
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
            HStack(spacing: 6) {
                Text(column.title)
                    .font(.headline)
                Spacer(minLength: 4)
                Text("\(cards.count)")
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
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
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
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
        }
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
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: card.column == .done ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text(card.comments > 0 ? "\(card.column.title)  ·  \(card.comments)" : card.column.title)
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Text(card.title)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 6) {
                    Text("Q\(card.quadrant)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.purple)
                    if let who = card.who {
                        Text(who)
                            .font(.caption)
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .lineLimit(1)
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            selected ? Color.accentColor.opacity(0.28) : Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
    }
}

struct MatrixView: View {
    @ObservedObject var model: DeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Color.clear.frame(width: 28, height: 16)
                    axis("Срочно")
                    axis("Не срочно")
                }
                HStack(alignment: .top, spacing: 10) {
                    sideLabel("Важно")
                    quad(1)
                    quad(2)
                }
                HStack(alignment: .top, spacing: 10) {
                    sideLabel("Не важно")
                    quad(3)
                    quad(4)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    private func axis(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
    }

    private func sideLabel(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .fixedSize()
            .rotationEffect(.degrees(-90))
            .frame(width: 28, height: 88)
    }

    private func quad(_ id: Int) -> some View {
        QuadrantWell(model: model, quadrant: id)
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
            HStack(spacing: 6) {
                Text("Q\(quadrant)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.purple)
                Text(model.quadrantTitle(quadrant))
                    .font(.headline)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Text("\(cards.count)")
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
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
                    Text(!model.hasQuery
                        ? "Перенесите сюда карточку."
                        : "Нет задач по этому запросу")
                        .font(.callout)
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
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
        }
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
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
    @DeskState private var deleting: TreeDeleteTarget?

    var body: some View {
        let rows = model.treeRows()
        VStack(alignment: .leading, spacing: 0) {
            if model.screenSelection.kind == .card, !model.screenSelection.isEmpty {
                HStack {
                    Button("Снять выбор") {
                        model.clearTreeSelection()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("tree-clear-selection")
                    Spacer()
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            treeHeader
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
                                .padding(.leading, CGFloat(row.depth + 1) * 16 + 24)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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

    private func submitSubtask(of parentID: String) {
        guard model.createSubtask(of: parentID, named: newTitle) != nil else { return }
        newTitle = ""
        addingParentID = nil
    }

    private var treeHeader: some View {
        HStack(spacing: 8) {
            Text("Задача")
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Статус")
                .frame(width: 140, alignment: .leading)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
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
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                if row.hasChildren {
                    Button {
                        toggle()
                    } label: {
                        Image(systemName: row.isOpen ? "chevron.down" : "chevron.right")
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(row.isOpen ? "Свернуть \(row.card.title)" : "Развернуть \(row.card.title)")
                } else {
                    Image(systemName: row.card.column == .done ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                }
                Text(row.card.title)
                    .lineLimit(1)
                    .help(row.card.title)
                if row.card.comments > 0 {
                    Text("\(row.card.comments)")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
            .padding(.leading, CGFloat(row.depth) * 16)
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(row.card.column.title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 140, alignment: .leading)
        }
        .padding(.vertical, 2)
        .background(selected ? Color.accentColor.opacity(0.22) : Color.clear)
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
