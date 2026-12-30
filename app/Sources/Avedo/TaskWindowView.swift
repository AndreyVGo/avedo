import AppKit
import AvedoCore
import SwiftUI

struct TaskWindowHost: View {
    @ObservedObject var model: AvedoModel
    @Binding var cardID: String?

    var body: some View {
        if let cardID {
            TaskWindowView(model: model, cardID: cardID)
        }
    }
}

struct TaskWindowView: View {
    @ObservedObject var model: AvedoModel
    var cardID: String

    @AvedoState private var titleDraft = ""
    @AvedoState private var descriptionDraft = ""
    @AvedoState private var fieldDrafts: [String: String] = [:]
    @AvedoState private var commentDraft = ""
    @AvedoState private var customName = ""
    @AvedoState private var showsLetterPicker = false
    @AvedoState private var letterQuery = ""
    @AvedoState private var letterQueryDraft = ""
    @AvedoState private var showsNotePicker = false
    @AvedoState private var noteQuery = ""
    @AvedoState private var noteQueryDraft = ""
    @AvedoState private var showsAddField = false
    @AvedoState private var pendingFieldDeletion: TaskFieldDefinition?
    @StateObject private var autosave = AvedoAutosave(delay: .milliseconds(500))
    @FocusState private var titleFocused: Bool
    @FocusState private var letterSearchFocused: Bool
    @FocusState private var noteSearchFocused: Bool

    var body: some View {
        Group {
            if let card = model.card(cardID) {
                window(card)
            } else {
                AvedoPlaceholder(title: "Задача не найдена", systemImage: "doc")
            }
        }
        .frame(minWidth: 560, minHeight: 460)
        .onAppear {
            loadDraftsFromCard()
        }
        .onChange(of: cardID) { _ in
            loadDraftsFromCard()
        }
        .onChange(of: model.taskFields) { _ in
            loadFieldDrafts()
        }
        .onChange(of: model.card(cardID)?.customFields ?? [:]) { newValue in
            syncFieldDrafts(from: newValue)
        }
        .onChange(of: model.card(cardID)?.title) { newValue in
            guard let newValue, !titleFocused, newValue != titleDraft else { return }
            titleDraft = newValue
        }
        .onChange(of: model.card(cardID)?.description) { newValue in
            guard let newValue, newValue != descriptionDraft else { return }
            descriptionDraft = newValue
        }
        .onDisappear {
            flushPendingChanges()
        }
        .sheet(isPresented: $showsAddField) {
            AddTaskFieldSheet(model: model, isPresented: $showsAddField)
        }
        .alert(
            pendingFieldDeletion.map { "Удалить поле «\($0.title)»?" } ?? "Удалить поле?",
            isPresented: Binding(
                get: { pendingFieldDeletion != nil },
                set: { if !$0 { pendingFieldDeletion = nil } }
            ),
            presenting: pendingFieldDeletion
        ) { field in
            let count = model.taskFieldUsageCount(field.id)
            Button(count == 0 ? "Удалить поле" : "Удалить поле и значения в \(count) задачах", role: .destructive) {
                model.removeTaskField(field.id)
                pendingFieldDeletion = nil
            }
            Button("Отмена", role: .cancel) {
                pendingFieldDeletion = nil
            }
        } message: { field in
            let count = model.taskFieldUsageCount(field.id)
            if count == 0 {
                Text("Поле есть во всех задачах, но нигде не заполнено. Определение поля исчезнет из списка полей всех задач.")
            } else {
                Text("Поле «\(field.title)» заполнено в \(count) из \(model.cards.count) задач. Вместе с определением будут удалены все \(count) значений во всех задачах.")
            }
        }
    }

    // MARK: - Черновики и автосохранение

    private func loadDraftsFromCard() {
        guard let card = model.card(cardID) else {
            titleDraft = ""
            descriptionDraft = ""
            fieldDrafts = [:]
            commentDraft = ""
            customName = ""
            return
        }
        titleDraft = card.title
        descriptionDraft = card.description
        loadFieldDrafts(reset: true)
        commentDraft = ""
        customName = ""
    }

    private func loadFieldDrafts(reset: Bool = false) {
        var next: [String: String] = [:]
        let values = model.card(cardID)?.customFields ?? [:]
        for field in model.taskFields {
            if reset {
                next[field.id] = values[field.id] ?? ""
            } else {
                next[field.id] = fieldDrafts[field.id] ?? values[field.id] ?? ""
            }
        }
        fieldDrafts = next
    }

    private func syncFieldDrafts(from values: [String: String]) {
        for field in model.taskFields {
            let stored = values[field.id] ?? ""
            let draft = fieldDrafts[field.id] ?? ""
            if field.validationError(for: draft) == nil, draft != stored {
                fieldDrafts[field.id] = stored
            }
        }
    }

    private var titleBinding: Binding<String> {
        Binding(
            get: { titleDraft },
            set: {
                titleDraft = $0
                scheduleAutosave()
            }
        )
    }

    private var descriptionBinding: Binding<String> {
        Binding(
            get: { descriptionDraft },
            set: {
                descriptionDraft = $0
                scheduleAutosave()
            }
        )
    }

    private func draftBinding(for field: TaskFieldDefinition) -> Binding<String> {
        Binding(
            get: { fieldDrafts[field.id] ?? model.card(cardID)?.customFields[field.id] ?? "" },
            set: {
                fieldDrafts[field.id] = $0
                scheduleAutosave()
            }
        )
    }

    private var validationReason: String? {
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return deskLocalized("Название задачи не может быть пустым")
        }
        if trimmed.count > TaskLimits.titleMaxLength {
            return deskLocalized("Название задачи длиннее 200 символов")
        }
        return nil
    }

    private var needsSave: Bool {
        guard let card = model.card(cardID) else { return false }
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != card.title { return true }
        if descriptionDraft != card.description { return true }
        for field in model.taskFields {
            let stored = card.customFields[field.id] ?? ""
            let draft = fieldDrafts[field.id] ?? stored
            if draft != stored { return true }
        }
        return false
    }

    private func scheduleAutosave() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { performAutosave() }
        )
    }

    private func performAutosave() -> AvedoAutosaveOutcome {
        guard let card = model.card(cardID) else { return .failed() }
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, trimmed != card.title {
            guard model.setTitle(cardID, trimmed) else { return .failed() }
        }
        if descriptionDraft != card.description {
            model.setDescription(cardID, descriptionDraft)
        }
        let current = model.card(cardID)
        for field in model.taskFields {
            let stored = current?.customFields[field.id] ?? ""
            let draft = fieldDrafts[field.id] ?? stored
            guard draft != stored, field.validationError(for: draft) == nil else { continue }
            if !model.setTaskFieldValue(cardID, fieldID: field.id, value: draft) { return .failed() }
        }
        return .saved()
    }

    private func flushPendingChanges() {
        autosave.cancel()
        _ = autosave.flush(
            validation: { nil },
            needsSave: { needsSave },
            save: { performAutosave() }
        )
        autosave.clearUndo()
    }

    private func commitTitle() {
        guard let card = model.card(cardID) else { return }
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            titleDraft = card.title
            scheduleAutosave()
            return
        }
        if trimmed != titleDraft {
            titleDraft = trimmed
        }
        if trimmed != card.title {
            _ = model.setTitle(cardID, trimmed)
        }
        scheduleAutosave()
    }

    private var feedbackState: AvedoAutosaveState {
        autosave.state == .idle ? .saved : autosave.state
    }

    // MARK: - Окно

    private func window(_ card: WorkCard) -> some View {
        VStack(spacing: 0) {
            header(card)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TaskSection("Описание") {
                        descriptionBlock
                    }
                    Divider()
                    TaskSection("Поля") {
                        fieldsBlock(card)
                    }
                    Divider()
                    TaskSection("Связи") {
                        linksBlock(card)
                    }
                    Divider()
                    TaskSection("Комментарии") {
                        commentsBlock(card)
                    }
                    Divider()
                    TaskSection("Переписка") {
                        correspondenceSection(card)
                    }
                    Divider()
                    TaskSection("Заметки") {
                        notesSection(card)
                    }
                    Divider()
                    TaskSection("Артефакты") {
                        artifactsSection(card)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 34)
                .frame(maxWidth: 860, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(card.title)
    }

    private func header(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("", text: titleBinding)
                .textFieldStyle(.plain)
                .font(.system(size: 22, weight: .semibold))
                .lineLimit(1)
                .focused($titleFocused)
                .onSubmit {
                    commitTitle()
                    titleFocused = false
                }
                .onChange(of: titleFocused) { focused in
                    if !focused { commitTitle() }
                }
                .accessibilityLabel("Название задачи")
                .accessibilityIdentifier("task-window-title")
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    titleFocused ? Color(nsColor: .textBackgroundColor) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(titleFocused ? Color.accentColor : Color.clear, lineWidth: 1)
                }

            HStack(spacing: 8) {
                statusMenu(card)
                quadrantMenu(card)
                Spacer(minLength: 8)
                AvedoAutosaveFeedback(
                    state: feedbackState,
                    canUndo: false,
                    identifier: "task-window",
                    onUndo: {},
                    showsUndo: false
                )
                .frame(minWidth: 84, alignment: .trailing)
                Button(card.column == .done ? "Вернуть в работу" : "Закрыть задачу") {
                    model.move(cardID, to: card.column == .done ? .work : .done)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .help(card.column == .done ? "Вернуть задачу в колонку «В работе»" : "Перенести задачу в «Закрыты»")
                .accessibilityIdentifier("task-close")
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 18)
        .padding(.bottom, 14)
        .frame(maxWidth: 860, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    private func statusMenu(_ card: WorkCard) -> some View {
        Menu {
            ForEach(WorkColumn.allCases) { column in
                Button {
                    model.move(cardID, to: column)
                } label: {
                    Text(column.title)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle()
                    .fill(TaskStyle.columnColor(card.column))
                    .frame(width: 8, height: 8)
                Text(card.column.title)
                    .font(.system(size: 12.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Сменить статус задачи")
        .accessibilityLabel("Статус задачи")
        .accessibilityIdentifier("task-status")
    }

    private func quadrantMenu(_ card: WorkCard) -> some View {
        Menu {
            ForEach(1 ... 4, id: \.self) { quadrant in
                Button {
                    model.setQuadrant(cardID, quadrant)
                } label: {
                    Text("Q\(quadrant)")
                }
            }
        } label: {
            HStack(spacing: 6) {
                TaskQuadrantBadge(quadrant: card.quadrant)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Квадрант")
        .accessibilityLabel("Квадрант")
        .accessibilityIdentifier("task-quadrant")
    }

    // MARK: - Описание

    private var descriptionBlock: some View {
        TextEditor(text: descriptionBinding)
            .font(.body)
            .frame(minHeight: 110)
            .accessibilityIdentifier("task-description")
    }

    // MARK: - Поля

    private struct FieldSlot: Identifiable {
        enum Kind {
            case responsible
            case field(TaskFieldDefinition)
        }

        let id: String
        let kind: Kind
        let wide: Bool
    }

    private func fieldSlots() -> [[FieldSlot]] {
        var slots: [FieldSlot] = [FieldSlot(id: "responsible", kind: .responsible, wide: false)]
        for field in model.taskFields {
            let wide = field.kind == .longText || field.kind == .link
            slots.append(FieldSlot(id: field.id, kind: .field(field), wide: wide))
        }
        var rows: [[FieldSlot]] = []
        var current: [FieldSlot] = []
        for slot in slots {
            if slot.wide {
                if !current.isEmpty {
                    rows.append(current)
                    current = []
                }
                rows.append([slot])
            } else {
                current.append(slot)
                if current.count == 2 {
                    rows.append(current)
                    current = []
                }
            }
        }
        if !current.isEmpty { rows.append(current) }
        return rows
    }

    private func fieldsBlock(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            ForEach(Array(fieldSlots().enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 20) {
                    ForEach(row) { slot in
                        fieldSlotView(slot, card: card)
                    }
                    if row.count == 1, !row[0].wide {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                    }
                }
            }
            if model.taskFields.isEmpty {
                Text("Своих полей пока нет.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button {
                showsAddField = true
            } label: {
                Label("Добавить поле", systemImage: "plus")
            }
            .buttonStyle(.bordered)
            .fixedSize()
            .accessibilityIdentifier("task-add-field")
        }
    }

    @ViewBuilder
    private func fieldSlotView(_ slot: FieldSlot, card: WorkCard) -> some View {
        switch slot.kind {
        case .responsible:
            responsibleField(card)
        case .field(let field):
            taskField(field, card: card)
        }
    }

    private func responsibleField(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Ответственный")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Menu {
                Button {
                    model.setWho(cardID, nil)
                } label: {
                    Text("Не выбран")
                }
                ForEach(responsibleNames, id: \.self) { name in
                    Button {
                        model.setWho(cardID, name)
                    } label: {
                        Text(name)
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if let who = card.who, !who.isEmpty {
                        TaskWhoBadge(name: who)
                        Text(who)
                            .lineLimit(1)
                    } else {
                        Image(systemName: "person.crop.circle")
                            .foregroundStyle(.secondary)
                        Text("Не выбран")
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .frame(height: 30)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .accessibilityLabel("Ответственный")
            .accessibilityIdentifier("task-who")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func taskField(_ field: TaskFieldDefinition, card: WorkCard) -> some View {
        let stored = card.customFields[field.id] ?? ""
        let draft = fieldDrafts[field.id] ?? stored
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(field.title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(field.title)
                Spacer(minLength: 4)
                deleteFieldButton(field)
            }
            TaskFieldControl(
                model: model,
                cardID: cardID,
                field: field,
                value: stored,
                draft: draftBinding(for: field)
            )
            if let error = field.validationError(for: draft) {
                fieldErrorText(error, field: field)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func deleteFieldButton(_ field: TaskFieldDefinition) -> some View {
        Button {
            pendingFieldDeletion = field
        } label: {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .frame(width: 20, height: 20)
        .help("Удалить поле «\(field.title)» из всех задач")
        .accessibilityLabel("Удалить поле «\(field.title)»")
        .accessibilityIdentifier("task-field-remove-\(field.id)")
    }

    private func fieldErrorText(_ error: String, field: TaskFieldDefinition) -> some View {
        Text(error)
            .font(.caption)
            .foregroundStyle(Color(nsColor: .systemRed))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("task-field-error-\(field.id)")
    }

    // MARK: - Связи

    private func linksBlock(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if card.branches.isEmpty {
                Text("Связей пока нет.")
                    .foregroundStyle(.secondary)
            }
            ForEach(TaskBranchKind.allCases) { kind in
                linkGroup(kind, card: card)
            }
        }
    }

    private func linkGroup(_ kind: TaskBranchKind, card: WorkCard) -> some View {
        let rows = indexedBranches(card.branches).filter { $0.branch.kind == kind }
        return HStack(alignment: .top, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: symbol(for: kind))
                    .font(.system(size: 13))
                    .foregroundStyle(symbolColor(for: kind))
                    .frame(width: 16, height: 16)
                Text(kind.label)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 112, alignment: .leading)
            .padding(.top, 5)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        Text(row.branch.name)
                            .lineLimit(1)
                            .help(row.branch.name)
                            .accessibilityIdentifier("task-branch-\(row.index)")
                        Spacer(minLength: 8)
                        Button {
                            model.removeBranch(cardID, at: row.index)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .help("Снять")
                        .accessibilityLabel("Снять")
                        .accessibilityIdentifier("task-branch-remove-\(row.index)")
                    }
                    .frame(minHeight: 24)
                }
                addLinkControl(kind)
            }
            .frame(maxWidth: 420, alignment: .leading)
        }
    }

    @ViewBuilder
    private func addLinkControl(_ kind: TaskBranchKind) -> some View {
        switch kind {
        case .customer, .contract, .project:
            SearchableOptionField(
                options: options(for: kind),
                placeholder: String(format: deskLocalized("Поиск: %@"), deskLocalized(kind.label)),
                identifier: linkIdentifier(kind),
                onSelect: { name in
                    switch kind {
                    case .customer: model.setCustomer(cardID, name)
                    case .contract: model.addBranch(cardID, kind: .contract, name: name)
                    case .project: model.addBranch(cardID, kind: .project, name: name)
                    case .custom: break
                    }
                }
            )
            .help(options(for: kind).isEmpty ? emptyHelp(kind.label) : String(format: deskLocalized("Найдите и добавьте связь «%@» из справочника"), deskLocalized(kind.label)))
        case .custom:
            HStack(spacing: 8) {
                TextField("Название", text: $customName)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-branch-name")
                Button("Указать") {
                    model.addBranch(cardID, kind: .custom, name: customName)
                    if !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        customName = ""
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Впишите название связи"
                    : "Добавить связь к задаче")
                .accessibilityIdentifier("task-branch-add")
            }
        }
    }

    private func options(for kind: TaskBranchKind) -> [String] {
        switch kind {
        case .customer: customerOptions
        case .contract: model.branchOptions(for: .contract)
        case .project: model.branchOptions(for: .project)
        case .custom: []
        }
    }

    private func linkIdentifier(_ kind: TaskBranchKind) -> String {
        switch kind {
        case .customer: "task-link-customer"
        case .contract: "task-link-contract"
        case .project: "task-link-project"
        case .custom: "task-branch-name"
        }
    }

    private func emptyHelp(_ title: String) -> String {
        switch title {
        case "Заказчик": return "Справочник компаний пуст — добавьте компанию типа «Заказчик»"
        case "Договор": return "Договоров пока нет — добавьте во вкладке «Договоры»"
        case "Проект": return "В дереве нет проектов"
        default: return "Список пуст"
        }
    }

    private func indexedBranches(_ branches: [TaskBranch]) -> [TaskBranchRow] {
        var seen: [String: Int] = [:]
        return branches.enumerated().map { index, branch in
            let key = "\(branch.kind.rawValue):\(branch.name)"
            let occurrence = seen[key, default: 0]
            seen[key] = occurrence + 1
            return TaskBranchRow(index: index, branch: branch, id: "\(key)#\(occurrence)")
        }
    }

    private func symbol(for kind: TaskBranchKind) -> String {
        switch kind {
        case .customer: "building.2"
        case .contract: "doc.text"
        case .project: "folder"
        case .custom: "tag"
        }
    }

    private func symbolColor(for kind: TaskBranchKind) -> Color {
        switch kind {
        case .customer: Color(nsColor: .systemPink)
        case .contract: Color(nsColor: .systemBrown)
        case .project: Color(nsColor: .systemGreen)
        case .custom: .secondary
        }
    }

    private var customerOptions: [String] {
        model.customerOptions
    }

    private var responsibleNames: [String] {
        var names = model.responsiblePersonNames
        if let current = model.card(cardID)?.who, !current.isEmpty, !names.contains(current) {
            names.append(current)
        }
        return names
    }

    // MARK: - Комментарии

    private func commentsBlock(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !card.commentEntries.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(card.commentEntries) { comment in
                        commentRow(comment)
                    }
                }
            }
            HStack(alignment: .top, spacing: 10) {
                TaskWhoBadge(name: deskLocalized("Вы"))
                VStack(alignment: .trailing, spacing: 8) {
                    TextField("", text: $commentDraft, prompt: Text("Написать комментарий"), axis: .vertical)
                        .lineLimit(2 ... 6)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("task-comment-input")
                    Button("Отправить") {
                        sendComment()
                    }
                    .buttonStyle(.bordered)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(commentDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("task-comment-send")
                }
            }
        }
    }

    private func commentRow(_ comment: TaskComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            TaskWhoBadge(name: comment.author)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(comment.author)
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(comment.date.formatted(AvedoDateText.dateTime))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
                Text(comment.text)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func sendComment() {
        guard model.addTaskComment(cardID, text: commentDraft) else { return }
        commentDraft = ""
    }

    // MARK: - Переписка

    @ViewBuilder
    private func correspondenceSection(_ card: WorkCard) -> some View {
        if card.letters.isEmpty && card.mail.isEmpty {
            Text("Переписки нет.")
                .foregroundStyle(.secondary)
        } else {
            if !card.letters.isEmpty {
                ForEach(card.letters) { link in
                    letterRow(card, link)
                }
            }
            if !card.mail.isEmpty {
                legacyMailRows(card)
            }
        }
        if let notice = model.taskLetterNotice {
            Text(notice)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("task-letter-notice")
        }
        if let text = model.channelText, card.mail.contains(where: { $0.id == text.id }) {
            Text(text.title)
                .font(.headline)
                .accessibilityIdentifier("task-mail-title")
            Text(text.text)
                .textSelection(.enabled)
                .accessibilityIdentifier("task-mail-text")
        }
        addLetterButton(card)
    }

    private func letterRow(_ card: WorkCard, _ link: TaskLetterLink) -> some View {
        let entry = model.indexEntry(for: link)
        return entityRow(
            icon: "envelope",
            title: link.line,
            titleIdentifier: "task-letter-\(link.linkKey)",
            subtitle: entry.map { "\($0.sender) · \(Date(timeIntervalSince1970: $0.received).formatted(AvedoDateText.dateTime))" },
            openLabel: "Открыть в Почте",
            openIdentifier: "task-letter-open-\(link.linkKey)",
            open: {
                model.openLetterFromTask(link)
                bringMainWindowForward()
            },
            removeLabel: "Снять",
            removeIdentifier: "task-letter-remove-\(link.linkKey)",
            remove: { model.unbindLetter(card.id, key: link.linkKey) }
        )
    }

    @ViewBuilder
    private func legacyMailRows(_ card: WorkCard) -> some View {
        ForEach(card.mail) { item in
            entityRow(
                icon: "envelope",
                title: item.line,
                titleIdentifier: "task-mail-\(item.id)",
                subtitle: nil,
                openLabel: "Открыть",
                openIdentifier: "task-mail-open-\(item.id)",
                open: { model.openCorrespondence(card.id, item.id) },
                removeLabel: "Снять",
                removeIdentifier: "task-mail-remove-\(item.id)",
                remove: { model.removeMail(card.id, item.id) }
            )
        }
    }

    private func bringMainWindowForward() {
        NSApp.activate(ignoringOtherApps: true)
        let taskWindow = NSApp.keyWindow
        let targets = NSApp.windows.filter { $0 !== taskWindow && $0.canBecomeMain }
        let main = targets.first(where: { $0.isVisible }) ?? targets.first
        main?.makeKeyAndOrderFront(nil)
    }

    private func addLetterButton(_ card: WorkCard) -> some View {
        Button {
            letterQuery = ""
            letterQueryDraft = ""
            showsLetterPicker = true
        } label: {
            Label("Добавить письмо", systemImage: "plus")
        }
        .buttonStyle(.bordered)
        .help("Выбрать письмо из локального индекса")
        .accessibilityIdentifier("task-letter-add")
        .popover(isPresented: $showsLetterPicker, arrowEdge: .bottom) {
            letterPicker(card)
        }
    }

    private func letterPicker(_ card: WorkCard) -> some View {
        let matches = model.pickerLetters(query: letterQuery)
        let shown = Array(matches.prefix(50))
        let linkedKeys = Set(card.letters.map(\.linkKey))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Поиск по теме или отправителю", text: $letterQueryDraft)
                    .textFieldStyle(.roundedBorder)
                    .focused($letterSearchFocused)
                    .accessibilityIdentifier("task-letter-picker-search")
            }
            if shown.isEmpty {
                Text(letterQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Локальный индекс писем пуст."
                    : "Писем по запросу нет.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("task-letter-picker-empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(shown) { link in
                            pickerRow(card, link, linkedKeys: linkedKeys)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(CGFloat(shown.count) * 46, 260))
                if matches.count > shown.count {
                    Text("Показаны первые \(shown.count) из \(matches.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(width: 340)
        .task(id: letterQueryDraft) {
            if letterQueryDraft == letterQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            letterQuery = letterQueryDraft
        }
        .onAppear {
            DispatchQueue.main.async {
                letterSearchFocused = true
            }
        }
    }

    private func pickerRow(_ card: WorkCard, _ link: TaskLetterLink, linkedKeys: Set<String>) -> some View {
        let entry = model.indexEntry(for: link)
        let linked = linkedKeys.contains(link.linkKey)
        return Button {
            model.bindLetterLink(card.id, link: link)
            showsLetterPicker = false
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: linked ? "checkmark.circle.fill" : "envelope")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.line)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if let entry {
                        HStack(spacing: 6) {
                            Text(entry.sender)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(Date(timeIntervalSince1970: entry.received).formatted(AvedoDateText.dateTime))
                                .lineLimit(1)
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if linked {
                    Text("Связано")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(linked ? "Письмо уже связано с задачей" : "Привязать письмо к задаче")
        .accessibilityIdentifier("task-letter-picker-item-\(link.linkKey)")
    }

    // MARK: - Заметки

    @ViewBuilder
    private func notesSection(_ card: WorkCard) -> some View {
        if card.notes.isEmpty {
            Text("Заметок пока нет.")
                .foregroundStyle(.secondary)
        } else {
            ForEach(card.notes) { link in
                noteRow(card, link)
            }
        }
        if let notice = model.taskNoteNotice {
            Text(notice)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("task-note-notice")
        }
        addNoteButton(card)
    }

    private func noteRow(_ card: WorkCard, _ link: TaskNoteLink) -> some View {
        let meta = noteMeta(link)
        return entityRow(
            icon: "note.text",
            title: noteTitle(link),
            titleIdentifier: "task-note-\(link.noteID)",
            subtitle: meta.isEmpty ? nil : meta,
            openLabel: "Открыть в Заметках",
            openIdentifier: "task-note-open-\(link.noteID)",
            open: {
                model.openNoteFromTask(link)
                bringMainWindowForward()
            },
            removeLabel: "Снять",
            removeIdentifier: "task-note-remove-\(link.noteID)",
            remove: { model.unbindNote(card.id, noteID: link.noteID) }
        )
    }

    private func noteTitle(_ link: TaskNoteLink) -> String {
        if let title = model.notesIndexEntries[link.noteID]?.title.trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }
        if let title = model.notesPicture?.notes.first(where: { $0.id == link.noteID })?.title
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !title.isEmpty {
            return title
        }
        let title = link.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? link.noteID : title
    }

    private func noteMeta(_ link: TaskNoteLink) -> String {
        var parts: [String] = []
        let entry = model.notesIndexEntries[link.noteID]
        let summary = model.notesPicture?.notes.first(where: { $0.id == link.noteID })
        let folder = entry?.folderName ?? summary?.folderName ?? ""
        if !folder.isEmpty { parts.append(folder) }
        let modified = entry?.modified ?? summary?.modified ?? 0
        if modified > 0 {
            parts.append(Date(timeIntervalSince1970: modified).formatted(AvedoDateText.dateTime))
        }
        return parts.joined(separator: " · ")
    }

    private func addNoteButton(_ card: WorkCard) -> some View {
        Button {
            noteQuery = ""
            noteQueryDraft = ""
            model.taskNoteNotice = nil
            showsNotePicker = true
        } label: {
            Label("Добавить заметку", systemImage: "plus")
        }
        .buttonStyle(.bordered)
        .help("Выбрать заметку из локального индекса")
        .accessibilityIdentifier("task-note-add")
        .popover(isPresented: $showsNotePicker, arrowEdge: .bottom) {
            notePicker(card)
        }
    }

    private func notePicker(_ card: WorkCard) -> some View {
        let matches = model.notesForPicker(query: noteQuery)
        let shown = Array(matches.prefix(50))
        let linkedIDs = Set(card.notes.map(\.noteID))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField("Поиск по названию или папке", text: $noteQueryDraft)
                    .textFieldStyle(.roundedBorder)
                    .focused($noteSearchFocused)
                    .accessibilityIdentifier("task-note-picker-search")
            }
            let isQueryEmpty = noteQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if shown.isEmpty {
                Text(isQueryEmpty
                    ? "Локальный индекс заметок пуст."
                    : "Заметок по запросу нет.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("task-note-picker-empty")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(shown) { link in
                            pickerNoteRow(card, link, linked: linkedIDs.contains(link.noteID))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: min(CGFloat(shown.count) * 46, 260))
                if matches.count > shown.count {
                    Text("Показаны первые \(shown.count) из \(matches.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(12)
        .frame(width: 340)
        .task(id: noteQueryDraft) {
            if noteQueryDraft == noteQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            noteQuery = noteQueryDraft
        }
        .onAppear {
            DispatchQueue.main.async {
                noteSearchFocused = true
            }
        }
    }

    private func pickerNoteRow(_ card: WorkCard, _ link: TaskNoteLink, linked: Bool) -> some View {
        let meta = noteMeta(link)
        return Button {
            model.bindNoteLink(card.id, link: link)
            showsNotePicker = false
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: linked ? "checkmark.circle.fill" : "note.text")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.line.isEmpty ? link.noteID : link.line)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    if !meta.isEmpty {
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                if linked {
                    Text("Связано")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(linked ? "Заметка уже связана с задачей" : "Привязать заметку к задаче")
        .accessibilityIdentifier("task-note-picker-item-\(link.noteID)")
    }

    // MARK: - Артефакты и общие строки

    private func artifactsSection(_ card: WorkCard) -> some View {
        ArtifactsSectionView(
            model: model,
            links: model.artifactLinks(for: card),
            notice: model.artifactsNotice,
            showsTitle: false,
            bind: { link in
                model.bindArtifact(to: card.id, link: link)
            },
            unbind: { artifactID in
                model.unbindArtifact(from: card.id, artifactID: artifactID)
            }
        )
    }

    private func entityRow(
        icon: String,
        title: String,
        titleIdentifier: String,
        subtitle: String?,
        openLabel: String,
        openIdentifier: String,
        open: @escaping () -> Void,
        removeLabel: String,
        removeIdentifier: String,
        remove: @escaping () -> Void
    ) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .accessibilityIdentifier(titleIdentifier)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                iconButton("arrow.up.forward.square", label: openLabel, help: openLabel, identifier: openIdentifier, action: open)
                iconButton("minus.circle", label: removeLabel, help: removeLabel, identifier: removeIdentifier, action: remove)
            }
            .fixedSize()
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .contain)
    }

    private func iconButton(
        _ symbol: String,
        label: String,
        help: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .controlSize(.small)
        .help(help)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

private struct TaskBranchRow: Identifiable {
    let index: Int
    let branch: TaskBranch
    let id: String
}

private struct TaskSection<Content: View>: View {
    let title: String
    let content: Content
    @AvedoState private var expanded = true

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 0 : -90))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 16)
            .padding(.bottom, expanded ? 12 : 16)
            if expanded {
                content
                    .padding(.bottom, 20)
            }
        }
    }
}

private struct TaskFieldControl: View {
    @ObservedObject var model: AvedoModel
    var cardID: String
    var field: TaskFieldDefinition
    var value: String
    @Binding var draft: String

    var body: some View {
        Group {
            switch field.kind {
            case .longText:
                TextEditor(text: $draft)
                    .font(.body)
                    .frame(minHeight: 80)
                    .accessibilityIdentifier("task-field-\(field.id)")
            case .date:
                DatePicker("", selection: dateBinding, displayedComponents: .date)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("task-field-\(field.id)")
            case .text, .number, .email, .phone:
                TextField("", text: $draft, prompt: Text(placeholder))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-field-\(field.id)")
            case .link:
                HStack(spacing: 6) {
                    TextField("", text: $draft, prompt: Text(placeholder))
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("task-field-\(field.id)")
                    Button {
                        guard let url = linkURL(draft) else { return }
                        NSWorkspace.shared.open(url)
                    } label: {
                        Image(systemName: "arrow.up.forward.square")
                    }
                    .buttonStyle(.borderless)
                    .disabled(linkURL(draft) == nil)
                    .help("Открыть ссылку")
                    .accessibilityLabel("Открыть ссылку")
                    .accessibilityIdentifier("task-field-open-\(field.id)")
                }
            case .choice:
                Picker("", selection: Binding(
                    get: { value },
                    set: { model.setTaskFieldValue(cardID, fieldID: field.id, value: $0) }
                )) {
                    Text("Не выбрано").tag("")
                    ForEach(field.options, id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("task-field-\(field.id)")
            case .checkbox:
                Toggle("", isOn: Binding(
                    get: { value == "1" || value.lowercased() == "true" },
                    set: { model.setTaskFieldValue(cardID, fieldID: field.id, value: $0 ? "1" : "0") }
                ))
                .labelsHidden()
                .toggleStyle(.checkbox)
                .frame(height: 30, alignment: .leading)
                .accessibilityIdentifier("task-field-\(field.id)")
            }
        }
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { parseDate(value) ?? Date() },
            set: { newDate in
                let text = formatDate(newDate)
                if field.validationError(for: text) == nil {
                    _ = model.setTaskFieldValue(cardID, fieldID: field.id, value: text)
                }
            }
        )
    }

    private func parseDate(_ raw: String) -> Date? {
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return Calendar.current.date(from: components)
    }

    private func formatDate(_ date: Date) -> String {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    private func linkURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    private var placeholder: String {
        switch field.kind {
        case .number: "Число"
        case .date: "ГГГГ-ММ-ДД"
        case .link: "https://…"
        case .email: "name@example.com"
        case .phone: "+7 999 123-45-67"
        default: "Значение"
        }
    }
}

private struct AddTaskFieldSheet: View {
    @ObservedObject var model: AvedoModel
    @Binding var isPresented: Bool
    @AvedoState private var title = ""
    @AvedoState private var kind: TaskCustomFieldKind = .text
    @AvedoState private var options = ""
    @AvedoState private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Новое поле задачи")
                .font(.headline)
            VStack(alignment: .leading, spacing: 10) {
                TextField("Название поля", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-new-field-title")
                HStack(spacing: 8) {
                    Text("Тип")
                        .frame(width: 80, alignment: .leading)
                    Picker("Тип", selection: $kind) {
                        ForEach(TaskCustomFieldKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("task-new-field-kind")
                }
                if kind == .choice {
                    TextField("Варианты через запятую", text: $options)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("task-new-field-options")
                }
            }
            if let errorText {
                Text(errorText)
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemRed))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Отмена") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Добавить") {
                    let parsed = options.split(separator: ",").map(String.init)
                    if model.addTaskField(title: title, kind: kind, options: parsed) != nil {
                        isPresented = false
                    } else {
                        errorText = kind == .choice
                            ? "Укажите название поля и хотя бы один вариант через запятую."
                            : "Укажите название поля."
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdd)
                .accessibilityIdentifier("task-new-field-submit")
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    private var cleanOptions: [String] {
        options
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private var canAdd: Bool {
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if kind == .choice { return !cleanOptions.isEmpty }
        return true
    }
}
