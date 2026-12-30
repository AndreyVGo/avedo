import AvedoCore
import SwiftUI

/// Редактор диаграммы: отчёт, тип, группировка, значение, сортировка и лимит.
/// Сверху — живое превью по текущим данным отчёта.
struct AnalyticsChartEditor: View {
    @ObservedObject var model: AvedoModel
    @Environment(\.dismiss) private var dismiss
    @AvedoState private var draft: AnalyticsChartDraft
    @StateObject private var autosave = AvedoAutosave()

    private static let limits: [Int] = [3, 5, 8, 12, 20]

    init(model: AvedoModel, chart: AnalyticsChart) {
        self.model = model
        _draft = AvedoState(initialValue: AnalyticsChartDraft(chart: chart))
    }

    private var report: AnalyticsReport? {
        model.analyticsReport(draft.report)
    }

    private var fields: [String: AnalyticsFieldDescriptor] {
        report.map { model.analyticsFieldMap(for: $0.source) } ?? [:]
    }

    private var columns: [AnalyticsFieldDescriptor] {
        (report?.columns ?? []).compactMap { fields[$0] }
    }

    private var validationReason: String? {
        draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? deskLocalized("Впишите название.")
            : nil
    }

    private var canSave: Bool {
        validationReason == nil
    }

    private var needsSave: Bool {
        guard canSave else { return false }
        let next = draft.chart()
        return model.analyticsChart(next.id) != next
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Название", text: $draft.title)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    preview
                    settings
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            Divider()
            HStack(spacing: 8) {
                Spacer(minLength: 8)
                AvedoAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "analytics-chart-editor",
                    onUndo: { undo() }
                )
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("analytics-chart-editor-close")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .frame(width: 560, height: 640)
        .accessibilityIdentifier("analytics-chart-editor")
        .onChange(of: draft) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    // MARK: - Превью

    private var preview: some View {
        AnalyticsChartContentView(result: model.analyticsChartResult(for: draft.chart()))
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .accessibilityIdentifier("analytics-chart-preview")
    }

    // MARK: - Параметры

    private var settings: some View {
        PanelBox(title: "Диаграмма") {
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    label("Отчёт")
                    reportPicker
                        .accessibilityIdentifier("analytics-chart-editor-report")
                }
                GridRow {
                    label("Тип")
                    kindPicker
                        .accessibilityIdentifier("analytics-chart-editor-kind")
                }
                GridRow {
                    label("Группировка")
                    groupPicker
                        .accessibilityIdentifier("analytics-chart-editor-group")
                }
                GridRow {
                    label("Значение")
                    measurePicker
                        .accessibilityIdentifier("analytics-chart-editor-measure")
                }
                GridRow {
                    label("Сортировка")
                    sortPicker
                        .accessibilityIdentifier("analytics-chart-editor-sort")
                }
                GridRow {
                    label("Лимит")
                    limitPicker
                        .accessibilityIdentifier("analytics-chart-editor-limit")
                }
            }
        }
    }

    private func label(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .foregroundStyle(.secondary)
            .frame(width: 96, alignment: .leading)
    }

    private var reportPicker: some View {
        Picker("Отчёт", selection: Binding(
            get: { draft.report },
            set: { id in
                let next = model.analyticsReport(id)
                draft.changeReport(
                    id,
                    report: next,
                    fields: next.map { model.analyticsFieldMap(for: $0.source) } ?? [:]
                )
            }
        )) {
            ForEach(model.analyticsReports) { item in
                Text(item.title.isEmpty ? item.id : item.title).tag(item.id)
            }
            if report == nil {
                Text("Нет отчёта.").tag(draft.report)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Отчёт")
    }

    private var kindPicker: some View {
        Picker("Тип", selection: Binding(
            get: { draft.kind },
            set: { kind in
                draft.changeKind(kind, report: report, fields: fields)
            }
        )) {
            ForEach(AnalyticsChartKind.allCases, id: \.self) { kind in
                Text(kind.title).tag(kind)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Тип")
    }

    private var groupPicker: some View {
        Picker("Группировка", selection: Binding<String?>(
            get: { draft.groupBy },
            set: { group in
                draft.groupBy = group
                draft.normalize(report: report, fields: fields)
            }
        )) {
            Text("—").tag(String?.none)
            ForEach(columns) { column in
                Text(column.title).tag(String?.some(column.id))
            }
            if let group = draft.groupBy, !columns.contains(where: { $0.id == group }) {
                Text("Нет поля.").tag(String?.some(group))
            }
        }
        .labelsHidden()
        .accessibilityLabel("Группировка")
    }

    private var measurePicker: some View {
        let options = AnalyticsChartMeasureOption.options(columns: columns)
        return Picker("Значение", selection: Binding(
            get: { draft.measureOptionID },
            set: { id in
                guard let option = options.first(where: { $0.id == id }) else { return }
                draft.select(measure: option)
            }
        )) {
            ForEach(options) { option in
                Text(option.title).tag(option.id)
            }
            if !options.contains(where: { $0.id == draft.measureOptionID }) {
                Text(draft.measure.title).tag(draft.measureOptionID)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Значение")
    }

    private var sortPicker: some View {
        Picker("Сортировка", selection: $draft.sort) {
            ForEach(AnalyticsChartSort.allCases, id: \.self) { sort in
                Text(sort.title).tag(sort)
            }
        }
        .labelsHidden()
        .accessibilityLabel("Сортировка")
    }

    private var limitPicker: some View {
        Picker("Лимит", selection: Binding<Int?>(
            get: { draft.limit },
            set: { draft.limit = $0 }
        )) {
            Text("Все").tag(Int?.none)
            ForEach(Self.limits, id: \.self) { limit in
                Text("\(limit)").tag(Int?.some(limit))
            }
        }
        .labelsHidden()
        .accessibilityLabel("Лимит")
        .disabled(draft.kind == .kpi)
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
        let chart = draft.chart()
        let previous = model.analyticsChart(chart.id)
        model.saveAnalyticsChart(chart)
        guard let previous else { return .saved() }
        let snapshot = AvedoAutosaveSnapshot(before: previous, after: chart)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.analyticsChart(chart.id)) { saved in
                model.saveAnalyticsChart(saved)
            }
            if restored { draft = AnalyticsChartDraft(chart: previous) }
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
