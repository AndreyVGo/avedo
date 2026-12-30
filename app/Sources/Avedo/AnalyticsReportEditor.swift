import AvedoCore
import SwiftUI

/// Редактор отчёта: источник, условия, колонки и сортировка.
struct AnalyticsReportEditor: View {
    @ObservedObject var model: AvedoModel
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var draft: AnalyticsReportDraft
    @StateObject private var autosave = AvedoAutosave()

    init(model: AvedoModel, report: AnalyticsReport) {
        self.model = model
        _draft = AvedoState(initialValue: AnalyticsReportDraft(report: report))
    }

    private var fields: [AnalyticsFieldDescriptor] {
        model.analyticsFields(for: draft.source)
    }

    private var fieldMap: [String: AnalyticsFieldDescriptor] {
        model.analyticsFieldMap(for: draft.source)
    }

    private var previewTable: AnalyticsTable {
        model.analyticsTable(for: draft.report(fields: fieldMap))
    }

    private var trimmedTitle: String {
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Недописанное условие не должно уйти в файл: сохраняем отчёт только
    /// когда все условия заполнены, а неизвестные поля сохранены как были.
    private var conditionsAreValid: Bool {
        draft.conditions.allSatisfy { condition in
            draft.isUnknownField(condition, fields: fieldMap)
                || draft.isValid(condition, fields: fieldMap)
        }
    }

    private var validationReason: String? {
        if trimmedTitle.isEmpty { return deskLocalized("Впишите название.") }
        if !conditionsAreValid { return deskLocalized("Заполните условия.") }
        return nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    private var nextReport: AnalyticsReport {
        var report = draft.report(fields: fieldMap)
        report.title = trimmedTitle
        return report
    }

    private var needsSave: Bool {
        guard canSave else { return false }
        guard let current = model.analyticsReport(nextReport.id) else { return true }
        return !current.sameContent(as: nextReport)
    }

    var body: some View {
        let table = previewTable
        return VStack(alignment: .leading, spacing: 0) {
            TextField("Название", text: $draft.title)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    previewBlock(table)
                    dataBlock
                    conditionsBlock
                    columnsBlock
                    sortBlock
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            Divider()
            HStack(spacing: 8) {
                Text(String(format: deskLocalized("Строк: %d"), table.totalRows))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("analytics-editor-rows")
                Spacer(minLength: 8)
                AvedoAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "analytics-editor",
                    onUndo: { undo() }
                )
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("analytics-editor-close")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 540, height: 640)
        .accessibilityIdentifier("analytics-editor")
        .onChange(of: draft) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    // MARK: - Превью

    private func previewBlock(_ table: AnalyticsTable) -> some View {
        PanelBox(title: "Превью") {
            if let empty = AnalyticsTableState.emptyTitle(for: table) {
                Text(LocalizedStringKey(empty))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                AnalyticsDataTableView(
                    table: table,
                    compact: true,
                    maxHeight: 150,
                    identifier: "analytics-editor-preview"
                )
            }
        }
    }

    // MARK: - Данные

    private var dataBlock: some View {
        PanelBox(title: "Данные") {
            Picker("Источник", selection: sourceBinding) {
                ForEach(model.analyticsSources) { source in
                    Text(source.title).tag(source.id)
                }
                if !model.analyticsSources.contains(where: { $0.id == draft.source }) {
                    Text(draft.source).tag(draft.source)
                }
            }
            .labelsHidden()
            .accessibilityLabel("Источник")
            .accessibilityIdentifier("analytics-editor-source")
        }
    }

    private var sourceBinding: Binding<String> {
        Binding(
            get: { draft.source },
            set: { source in
                draft.changeSource(source, fields: model.analyticsFields(for: source))
            }
        )
    }

    // MARK: - Условия

    private var conditionsBlock: some View {
        PanelBox(title: "Условия", count: draft.conditions.isEmpty ? nil : draft.conditions.count) {
            VStack(alignment: .leading, spacing: 8) {
                if draft.conditions.count > 1 {
                    Picker("Условия", selection: $draft.combinator) {
                        ForEach(AnalyticsCombinator.allCases, id: \.self) { combinator in
                            Text(combinator.title).tag(combinator)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 120)
                    .accessibilityLabel("Условия")
                }
                ForEach($draft.conditions) { $condition in
                    conditionRow($condition)
                    Divider()
                }
                Button("＋ Условие") { addCondition() }
                    .accessibilityIdentifier("analytics-editor-add-condition")
            }
        }
    }

    private func conditionRow(_ condition: Binding<AnalyticsReportDraft.Condition>) -> some View {
        let descriptor = fieldMap[condition.wrappedValue.field]
        let invalid = descriptor != nil
            && !draft.isValid(condition.wrappedValue, fields: fieldMap)
        return HStack(spacing: 6) {
            fieldPicker(condition)
                .frame(width: 140)
            operatorPicker(condition, descriptor: descriptor)
                .frame(width: 118)
            valueControls(condition, descriptor: descriptor)
                .disabled(descriptor == nil)
            if invalid {
                Image(systemName: "exclamationmark.circle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Нет значения.")
            }
            Button {
                draft.conditions.removeAll { $0.id == condition.wrappedValue.id }
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Удалить")
        }
    }

    private func fieldPicker(_ condition: Binding<AnalyticsReportDraft.Condition>) -> some View {
        Picker("Поле", selection: Binding(
            get: { condition.wrappedValue.field },
            set: { field in
                condition.wrappedValue.field = field
                let type = fieldMap[field]?.type
                let operators = type?.operators ?? []
                condition.wrappedValue.op = operators.first ?? condition.wrappedValue.op
                condition.wrappedValue.values = []
            }
        )) {
            ForEach(fields) { field in
                Text(field.title).tag(field.id)
            }
            if fieldMap[condition.wrappedValue.field] == nil {
                Text("Нет поля.").tag(condition.wrappedValue.field)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Поле")
    }

    private func operatorPicker(
        _ condition: Binding<AnalyticsReportDraft.Condition>,
        descriptor: AnalyticsFieldDescriptor?
    ) -> some View {
        let operators = descriptor?.type.operators ?? []
        return Picker("Оператор", selection: Binding(
            get: { condition.wrappedValue.op },
            set: { op in
                condition.wrappedValue.op = op
                adjustValues(&condition.wrappedValue)
            }
        )) {
            ForEach(operators, id: \.self) { op in
                Text(op.title).tag(op)
            }
            if !operators.contains(condition.wrappedValue.op) {
                Text(condition.wrappedValue.op.title).tag(condition.wrappedValue.op)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Оператор")
    }

    @ViewBuilder
    private func valueControls(
        _ condition: Binding<AnalyticsReportDraft.Condition>,
        descriptor: AnalyticsFieldDescriptor?
    ) -> some View {
        let op = condition.wrappedValue.op
        if op.needsTwoValues {
            HStack(spacing: 6) {
                valueField(condition, index: 0, type: descriptor?.type ?? .text)
                valueField(condition, index: 1, type: descriptor?.type ?? .text)
            }
        } else if op.needsValue {
            if descriptor?.type == .choice,
               op == .equals || op == .notEquals {
                choicePicker(condition, options: descriptor?.options ?? [])
            } else {
                valueField(condition, index: 0, type: descriptor?.type ?? .text)
            }
        }
    }

    private func choicePicker(
        _ condition: Binding<AnalyticsReportDraft.Condition>,
        options: [AnalyticsChoiceOption]
    ) -> some View {
        Picker("Значение", selection: valueBinding(condition, index: 0)) {
            Text("—").tag("")
            ForEach(options) { option in
                Text(option.title).tag(option.value)
            }
            let current = condition.wrappedValue.values.first ?? ""
            if !current.isEmpty, !options.contains(where: { $0.value == current }) {
                Text(current).tag(current)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Значение")
    }

    private func valueField(
        _ condition: Binding<AnalyticsReportDraft.Condition>,
        index: Int,
        type: AnalyticsFieldType
    ) -> some View {
        TextField(placeholder(type), text: valueBinding(condition, index: index))
            .textFieldStyle(.roundedBorder)
            .accessibilityLabel("Значение")
    }

    private func placeholder(_ type: AnalyticsFieldType) -> String {
        switch type {
        case .date:
            "ГГГГ-ММ-ДД"
        case .number, .money:
            "0"
        default:
            ""
        }
    }

    private func valueBinding(
        _ condition: Binding<AnalyticsReportDraft.Condition>,
        index: Int
    ) -> Binding<String> {
        Binding(
            get: {
                index < condition.wrappedValue.values.count ? condition.wrappedValue.values[index] : ""
            },
            set: { text in
                while condition.wrappedValue.values.count <= index {
                    condition.wrappedValue.values.append("")
                }
                condition.wrappedValue.values[index] = text
            }
        )
    }

    private func adjustValues(_ condition: inout AnalyticsReportDraft.Condition) {
        if condition.op.needsTwoValues {
            while condition.values.count < 2 {
                condition.values.append("")
            }
            if condition.values.count > 2 {
                condition.values = Array(condition.values.prefix(2))
            }
        } else if condition.op.needsValue {
            if condition.values.isEmpty {
                condition.values = [""]
            } else if condition.values.count > 1 {
                condition.values = [condition.values[0]]
            }
        } else {
            condition.values = []
        }
    }

    private func addCondition() {
        guard let field = fields.first else { return }
        let op = field.type.operators.first ?? .equals
        var condition = AnalyticsReportDraft.Condition(field: field.id, op: op)
        adjustValues(&condition)
        draft.conditions.append(condition)
    }

    // MARK: - Колонки

    private var columnsBlock: some View {
        PanelBox(title: "Колонки", count: draft.columns.isEmpty ? nil : draft.columns.count) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(draft.columns.enumerated()), id: \.offset) { index, fieldID in
                    columnRow(fieldID, index: index)
                }
                if !availableColumns.isEmpty {
                    addColumnPicker
                }
            }
        }
    }

    private var availableColumns: [AnalyticsFieldDescriptor] {
        fields.filter { !draft.columns.contains($0.id) }
    }

    private var addColumnPicker: some View {
        Picker("Колонка", selection: addColumnBinding) {
            Text(LocalizedStringKey("＋ Колонка")).tag("")
            ForEach(availableColumns) { field in
                Text(field.title).tag(field.id)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Колонка")
        .accessibilityIdentifier("analytics-editor-add-column")
    }

    private var addColumnBinding: Binding<String> {
        Binding(
            get: { "" },
            set: { fieldID in
                guard !fieldID.isEmpty, !draft.columns.contains(fieldID) else { return }
                draft.columns.append(fieldID)
            }
        )
    }

    private func columnRow(_ fieldID: String, index: Int) -> some View {
        let descriptor = fieldMap[fieldID]
        return HStack(spacing: 6) {
            if let descriptor {
                Text(descriptor.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Text("Нет поля.")
                    .foregroundStyle(.secondary)
                Text(fieldID)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button {
                moveColumn(fieldID, by: -1)
            } label: {
                Image(systemName: "arrow.up")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(index == 0)
            .help("Выше")
            .accessibilityLabel("Выше")
            .accessibilityIdentifier("analytics-editor-column-up-\(fieldID)")
            Button {
                moveColumn(fieldID, by: 1)
            } label: {
                Image(systemName: "arrow.down")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .disabled(index == draft.columns.count - 1)
            .help("Ниже")
            .accessibilityLabel("Ниже")
            .accessibilityIdentifier("analytics-editor-column-down-\(fieldID)")
            Button {
                draft.columns.removeAll { $0 == fieldID }
            } label: {
                Image(systemName: "minus.circle")
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .help("Убрать")
            .accessibilityLabel("Убрать")
            .accessibilityIdentifier("analytics-editor-column-remove-\(fieldID)")
        }
        .frame(minHeight: 26)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-editor-column-\(fieldID)")
    }

    private func moveColumn(_ id: String, by offset: Int) {
        guard let index = draft.columns.firstIndex(of: id) else { return }
        let next = index + offset
        guard draft.columns.indices.contains(next) else { return }
        draft.columns.swapAt(index, next)
    }

    // MARK: - Сортировка

    private var sortBlock: some View {
        PanelBox(title: "Сортировка", count: draft.sort.isEmpty ? nil : draft.sort.count) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(draft.sort.enumerated()), id: \.offset) { index, _ in
                    sortRow(index)
                }
                Button("＋ Сортировка") { addSort() }
                    .disabled(fields.isEmpty)
                    .accessibilityIdentifier("analytics-editor-add-sort")
            }
        }
    }

    private func sortRow(_ index: Int) -> some View {
        HStack(spacing: 6) {
            Picker("Поле", selection: Binding(
                get: { draft.sort[index].field },
                set: { draft.sort[index].field = $0 }
            )) {
                ForEach(fields) { field in
                    Text(field.title).tag(field.id)
                }
                if fieldMap[draft.sort[index].field] == nil {
                    Text("Нет поля.").tag(draft.sort[index].field)
                }
            }
            .labelsHidden()
            .accessibilityLabel("Поле")
            Picker("Направление", selection: Binding(
                get: { draft.sort[index].direction },
                set: { draft.sort[index].direction = $0 }
            )) {
                ForEach(AnalyticsSortDirection.allCases, id: \.self) { direction in
                    Text(direction.symbol).tag(direction)
                }
            }
            .labelsHidden()
            .frame(width: 64)
            .accessibilityLabel("Направление")
            Spacer(minLength: 4)
            Button {
                draft.sort.remove(at: index)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Удалить")
        }
    }

    private func addSort() {
        guard let field = fields.first else { return }
        let fieldID = draft.columns.first { fieldMap[$0] != nil } ?? field.id
        draft.sort.append(AnalyticsSort(field: fieldID))
    }

    // MARK: - Сохранение

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func saveNow() -> AvedoAutosaveOutcome {
        guard validationReason == nil else { return .failed(validationReason ?? "") }
        let next = nextReport
        guard let previous = model.analyticsReport(next.id) else { return .saved() }
        model.updateAnalyticsReport(next)
        let snapshot = AvedoAutosaveSnapshot(
            before: previous,
            after: next,
            equals: { $0.sameContent(as: $1) }
        )
        return .saved(undo: {
            let restored = snapshot.undo(current: model.analyticsReport(next.id)) { report in
                model.updateAnalyticsReport(report)
            }
            if restored { draft = AnalyticsReportDraft(report: previous) }
            return restored
        })
    }

    private func undo() {
        autosave.undo(failureReason: deskLocalized("Не удалось отменить."))
    }

    private func flush() -> Bool {
        autosave.flush(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func close() {
        if flush() { dismiss() }
    }
}
