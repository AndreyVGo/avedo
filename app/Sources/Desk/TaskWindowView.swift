import AppKit
import DeskCore
import SwiftUI

struct TaskWindowHost: View {
    @ObservedObject var model: DeskModel
    @Binding var cardID: String?

    var body: some View {
        if let cardID {
            TaskWindowView(model: model, cardID: cardID)
        }
    }
}

struct TaskWindowView: View {
    @ObservedObject var model: DeskModel
    var cardID: String
    @DeskState private var customName = ""
    @DeskState private var descriptionDraft = ""
    @DeskState private var showsLetterPicker = false
    @DeskState private var letterQuery = ""
    @DeskState private var letterQueryDraft = ""
    @DeskState private var showsNotePicker = false
    @DeskState private var noteQuery = ""
    @DeskState private var noteQueryDraft = ""
    @DeskState private var showsAddField = false
    @DeskState private var pendingFieldDeletion: TaskFieldDefinition?
    @DeskState private var fieldDrafts: [String: String] = [:]

    var body: some View {
        Group {
            if let card = model.card(cardID) {
                NavigationStack {
                    form(card)
                }
            } else {
                DeskPlaceholder(title: "Задача не найдена", systemImage: "doc")
            }
        }
        .frame(minWidth: 560, minHeight: 460)
        .onAppear {
            descriptionDraft = model.card(cardID)?.description ?? ""
            loadFieldDrafts()
        }
        .onChange(of: cardID) { _ in
            descriptionDraft = model.card(cardID)?.description ?? ""
            loadFieldDrafts()
        }
        .onChange(of: model.taskFields) { _ in
            loadFieldDrafts()
        }
        .onChange(of: model.card(cardID)?.customFields ?? [:]) { newValue in
            for field in model.taskFields {
                let stored = newValue[field.id] ?? ""
                let draft = fieldDrafts[field.id] ?? ""
                if field.validationError(for: draft) == nil, draft != stored {
                    fieldDrafts[field.id] = stored
                }
            }
        }
        .onDisappear {
            if let current = model.card(cardID)?.description, current != descriptionDraft {
                model.setDescription(cardID, descriptionDraft)
            }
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

    private func loadFieldDrafts() {
        var next: [String: String] = [:]
        let values = model.card(cardID)?.customFields ?? [:]
        for field in model.taskFields {
            next[field.id] = fieldDrafts[field.id] ?? values[field.id] ?? ""
        }
        fieldDrafts = next
    }

    private func draftBinding(for field: TaskFieldDefinition) -> Binding<String> {
        Binding(
            get: { fieldDrafts[field.id] ?? model.card(cardID)?.customFields[field.id] ?? "" },
            set: { fieldDrafts[field.id] = $0 }
        )
    }

    private func deleteFieldButton(_ field: TaskFieldDefinition) -> some View {
        Button {
            pendingFieldDeletion = field
        } label: {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .frame(width: 24)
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

    private func form(_ card: WorkCard) -> some View {
        Form {
            Section {
                header(card)
            }
            Section("Поля") {
                Picker("Ответственный", selection: responsibleChoice) {
                    Text("Не выбран").tag("")
                    ForEach(responsibleNames, id: \.self) { name in
                        Text(name).tag(name)
                    }
                }
                .accessibilityIdentifier("task-who")
            }
            Section("Поля задачи") {
                if model.taskFields.isEmpty {
                    Text("Своих полей пока нет.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ForEach(model.taskFields) { field in
                        if field.kind == .longText {
                            HStack(spacing: 8) {
                                Text(field.title)
                                    .font(.callout)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .help(field.title)
                                Spacer(minLength: 8)
                                deleteFieldButton(field)
                            }
                            TaskFieldControl(
                                model: model,
                                cardID: cardID,
                                field: field,
                                value: card.customFields[field.id] ?? "",
                                draft: draftBinding(for: field)
                            )
                            if let error = field.validationError(for: fieldDrafts[field.id] ?? card.customFields[field.id] ?? "") {
                                fieldErrorText(error, field: field)
                            }
                        } else {
                            TaskFieldRow(
                                model: model,
                                cardID: cardID,
                                field: field,
                                value: card.customFields[field.id] ?? "",
                                draft: draftBinding(for: field),
                                onDelete: { pendingFieldDeletion = field }
                            )
                            if let error = field.validationError(for: fieldDrafts[field.id] ?? card.customFields[field.id] ?? "") {
                                fieldErrorText(error, field: field)
                                    .padding(.leading, 178)
                            }
                        }
                    }
                }
                Button {
                    showsAddField = true
                } label: {
                    Label("Добавить поле", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize()
                .accessibilityIdentifier("task-add-field")
                Text("Поля общие для всех задач")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Описание") {
                TextEditor(text: $descriptionDraft)
                    .font(.body)
                    .frame(minHeight: 140)
                    .accessibilityIdentifier("task-description")
                    .task(id: descriptionDraft) {
                        guard let current = model.card(cardID)?.description, current != descriptionDraft else { return }
                        try? await Task.sleep(for: .milliseconds(500))
                        guard !Task.isCancelled else { return }
                        if let latest = model.card(cardID)?.description, latest != descriptionDraft {
                            model.setDescription(cardID, descriptionDraft)
                        }
                    }
            }
            Section("Связи") {
                linksList(card)
                addLinkRows
            }
            Section("Переписка") {
                correspondenceSection(card)
            }
            Section("Заметки") {
                notesSection(card)
            }
            Section("Артефакты") {
                artifactsSection(card)
            }
        }
        .formStyle(.grouped)
        .navigationTitle(card.title)
    }

    private func header(_ card: WorkCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(card.title)
                .font(.title2.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("task-window-title")
            HStack(spacing: 8) {
                Picker("Статус", selection: Binding(
                    get: { card.column },
                    set: { model.move(cardID, to: $0) }
                )) {
                    ForEach(WorkColumn.allCases) { column in
                        Text(column.title).tag(column)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .frame(minWidth: 150)
                .help("Сменить статус задачи")
                .accessibilityLabel("Статус задачи")
                .accessibilityIdentifier("task-status")
                Text("Q\(card.quadrant)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .foregroundStyle(.secondary)
                if card.comments > 0 {
                    Label("\(card.comments)", systemImage: "bubble.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button(card.column == .done ? "Вернуть в работу" : "Закрыть задачу") {
                    model.move(cardID, to: card.column == .done ? .work : .done)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .help(card.column == .done ? "Вернуть задачу в колонку «В работе»" : "Перенести задачу в «Закрыты»")
                .accessibilityIdentifier("task-close")
            }
        }
    }

    @ViewBuilder
    private func linksList(_ card: WorkCard) -> some View {
        if card.branches.isEmpty {
            Text("Связей пока нет.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            ForEach(indexedBranches(card.branches)) { item in
                HStack(spacing: 8) {
                    Image(systemName: symbol(for: item.branch.kind))
                        .foregroundStyle(symbolColor(for: item.branch.kind))
                        .frame(width: 16, height: 16)
                    if item.branch.kind != .custom {
                        Text(item.branch.kind.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text(item.branch.name)
                        .lineLimit(1)
                        .help(item.branch.name)
                        .accessibilityIdentifier("task-branch-\(item.index)")
                    Spacer(minLength: 8)
                    Button("Снять") {
                        model.removeBranch(cardID, at: item.index)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("task-branch-remove-\(item.index)")
                }
            }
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

    private var addLinkRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Добавить связь")
                .font(.caption)
                .foregroundStyle(.secondary)
            addLinkRow("Заказчик", symbol: "building.2", options: customerOptions, identifier: "task-link-customer") { name in
                model.setCustomer(cardID, name)
            }
            addLinkRow("Договор", symbol: "doc.text", options: model.branchOptions(for: .contract), identifier: "task-link-contract") { name in
                model.addBranch(cardID, kind: .contract, name: name)
            }
            addLinkRow("Проект", symbol: "folder", options: model.branchOptions(for: .project), identifier: "task-link-project") { name in
                model.addBranch(cardID, kind: .project, name: name)
            }
            HStack(spacing: 8) {
                Image(systemName: "tag")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                Text("Своя")
                    .frame(width: 90, alignment: .leading)
                TextField("Название", text: $customName)
                    .accessibilityIdentifier("task-branch-name")
                Button("Указать") {
                    model.addBranch(cardID, kind: .custom, name: customName)
                    if !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        customName = ""
                    }
                }
                .buttonStyle(.bordered)
                .disabled(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .help(customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? "Впишите название связи"
                    : "Добавить связь к задаче")
                .accessibilityIdentifier("task-branch-add")
            }
        }
    }

    private func addLinkRow(
        _ title: String,
        symbol: String,
        options: [String],
        identifier: String,
        add: @escaping (String) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            Text(LocalizedStringKey(title))
                .frame(width: 90, alignment: .leading)
            SearchableOptionField(
                options: options,
                placeholder: String(format: deskLocalized("Поиск: %@"), deskLocalized(title)),
                identifier: identifier,
                onSelect: add
            )
            .help(options.isEmpty ? emptyHelp(title) : String(format: deskLocalized("Найдите и добавьте связь «%@» из справочника"), deskLocalized(title)))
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
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "envelope")
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(link.line)
                    .accessibilityIdentifier("task-letter-\(link.linkKey)")
                if let entry {
                    HStack(spacing: 6) {
                        Text(entry.sender)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(Date(timeIntervalSince1970: entry.received).formatted(DeskDateText.dateTime))
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Button("Открыть в Почте") {
                model.openLetterFromTask(link)
                bringMainWindowForward()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("task-letter-open-\(link.linkKey)")
            Button("Снять") {
                model.unbindLetter(card.id, key: link.linkKey)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("task-letter-remove-\(link.linkKey)")
        }
    }

    @ViewBuilder
    private func legacyMailRows(_ card: WorkCard) -> some View {
        ForEach(card.mail) { item in
            HStack {
                Image(systemName: "envelope")
                    .foregroundStyle(.secondary)
                    .frame(width: 16, height: 16)
                Text(item.line)
                    .accessibilityIdentifier("task-mail-\(item.id)")
                Spacer()
                Button("Открыть") {
                    model.openCorrespondence(card.id, item.id)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("task-mail-open-\(item.id)")
                Button("Снять") {
                    model.removeMail(card.id, item.id)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("task-mail-remove-\(item.id)")
            }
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
            Text("Только проиндексированные письма")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("task-letter-picker-note")
            TextField("Поиск по теме или отправителю", text: $letterQueryDraft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("task-letter-picker-search")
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
        .frame(width: 380)
        .task(id: letterQueryDraft) {
            if letterQueryDraft == letterQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            letterQuery = letterQueryDraft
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
                            Text(Date(timeIntervalSince1970: entry.received).formatted(DeskDateText.dateTime))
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
        let folder = noteFolder(link)
        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: "note.text")
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 2) {
                Text(noteTitle(link))
                    .lineLimit(2)
                    .accessibilityIdentifier("task-note-\(link.noteID)")
                if !folder.isEmpty {
                    Text(folder)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button("Открыть в Заметках") {
                model.openNoteFromTask(link)
                bringMainWindowForward()
            }
            .buttonStyle(.bordered)
            .help("Открыть заметку в разделе «Заметки»")
            .accessibilityIdentifier("task-note-open-\(link.noteID)")
            Button("Снять") {
                model.unbindNote(card.id, noteID: link.noteID)
            }
            .buttonStyle(.bordered)
            .help("Снять связь заметки с задачей")
            .accessibilityIdentifier("task-note-remove-\(link.noteID)")
        }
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

    private func noteFolder(_ link: TaskNoteLink) -> String {
        if let folder = model.notesIndexEntries[link.noteID]?.folderName, !folder.isEmpty { return folder }
        return model.notesPicture?.notes.first(where: { $0.id == link.noteID })?.folderName ?? ""
    }

    private func noteMeta(_ link: TaskNoteLink) -> String {
        var parts: [String] = []
        let entry = model.notesIndexEntries[link.noteID]
        let summary = model.notesPicture?.notes.first(where: { $0.id == link.noteID })
        let folder = entry?.folderName ?? summary?.folderName ?? ""
        if !folder.isEmpty { parts.append(folder) }
        let modified = entry?.modified ?? summary?.modified ?? 0
        if modified > 0 {
            parts.append(Date(timeIntervalSince1970: modified).formatted(DeskDateText.dateTime))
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
            Text("Только проиндексированные заметки")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("task-note-picker-note")
            TextField("Поиск по названию или папке", text: $noteQueryDraft)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("task-note-picker-search")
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
        .frame(width: 380)
        .task(id: noteQueryDraft) {
            if noteQueryDraft == noteQuery { return }
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            noteQuery = noteQueryDraft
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

    private var responsibleChoice: Binding<String> {
        Binding(
            get: { model.card(cardID)?.who ?? "" },
            set: { value in
                model.setWho(cardID, value.isEmpty ? nil : value)
            }
        )
    }
}

private struct TaskBranchRow: Identifiable {
    let index: Int
    let branch: TaskBranch
    let id: String
}

private struct TaskFieldRow: View {
    @ObservedObject var model: DeskModel
    var cardID: String
    var field: TaskFieldDefinition
    var value: String
    @Binding var draft: String
    var onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(field.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 170, alignment: .leading)
                .help(field.title)
            TaskFieldControl(
                model: model,
                cardID: cardID,
                field: field,
                value: value,
                draft: $draft
            )
            Button(role: .destructive) {
                onDelete()
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .frame(width: 24)
            .help("Удалить поле «\(field.title)» из всех задач")
            .accessibilityLabel("Удалить поле «\(field.title)»")
            .accessibilityIdentifier("task-field-remove-\(field.id)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TaskFieldControl: View {
    @ObservedObject var model: DeskModel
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
                    .labelsHidden()
                    .accessibilityIdentifier("task-field-\(field.id)")
            case .text, .number, .date, .link, .email, .phone:
                TextField("", text: $draft, prompt: Text(placeholder))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("task-field-\(field.id)")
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
                .accessibilityIdentifier("task-field-\(field.id)")
            }
        }
        .task(id: draft) {
            guard isTextKind, field.validationError(for: draft) == nil else { return }
            guard draft != (model.card(cardID)?.customFields[field.id] ?? "") else { return }
            let target = draft
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            if (model.card(cardID)?.customFields[field.id] ?? "") == target { return }
            model.setTaskFieldValue(cardID, fieldID: field.id, value: target)
        }
    }

    private var isTextKind: Bool {
        switch field.kind {
        case .text, .longText, .number, .date, .link, .email, .phone:
            return true
        case .choice, .checkbox:
            return false
        }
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
    @ObservedObject var model: DeskModel
    @Binding var isPresented: Bool
    @DeskState private var title = ""
    @DeskState private var kind: TaskCustomFieldKind = .text
    @DeskState private var options = ""
    @DeskState private var errorText: String?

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
