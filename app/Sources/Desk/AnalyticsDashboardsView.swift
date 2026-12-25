import DeskCore
import SwiftUI

/// Список дашбордов и открытый дашборд. Дашборд — сетка виджетов,
/// виджет ссылается на сохранённый отчёт или диаграмму.
struct AnalyticsDashboardsView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var renaming: AnalyticsDashboard?
    @DeskState private var picker: AnalyticsWidgetPickerTarget?

    var body: some View {
        Group {
            if let dashboard = model.analyticsSelectedDashboard {
                AnalyticsDashboardCanvas(
                    model: model,
                    dashboard: dashboard,
                    onRequestWidgetPicker: { picker = $0 }
                )
                .id(dashboard.id)
            } else {
                list
            }
        }
        // Листы живут на общем контейнере, а не внутри веток условия:
        // SwiftUI не показывает лист, прикреплённый к сменяемой ветке
        // (список ↔ канвас), а канвас вдобавок пересобирается при правке виджетов.
        .sheet(item: $renaming) { dashboard in
            AnalyticsDashboardEditor(model: model, dashboard: dashboard)
                .id(dashboard.id)
        }
        .sheet(item: $picker) { target in
            AnalyticsWidgetPicker(model: model, target: target) { source in
                model.applyAnalyticsWidgetPick(
                    source,
                    for: target.widgetID,
                    inDashboard: target.dashboardID
                )
            }
        }
    }

    private var list: some View {
        DirectoryScaffold(
            items: model.analyticsDashboards,
            controls: { controls },
            header: { headerRow },
            row: { dashboard in
                row(dashboard)
            },
            empty: {
                DirectoryEmptyState(title: "Пока пусто.", systemImage: "square.grid.2x2")
            }
        )
        .accessibilityIdentifier("analytics-dashboards")
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button("＋ Дашборд") {
                model.createAnalyticsDashboard()
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("analytics-add-dashboard")
            Spacer(minLength: 8)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Дашборд")
            DirectoryHeaderCell("Виджетов", width: 96, alignment: .trailing)
            DirectoryHeaderCell("", width: 24, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func row(_ dashboard: AnalyticsDashboard) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(dashboard.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(dashboard.widgets.count)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .trailing)
            EllipsisMenu(
                label: "Действия с \(dashboard.title)",
                identifier: "analytics-dashboard-menu-\(dashboard.id)"
            ) {
                Button("Открыть") {
                    model.selectAnalyticsDashboard(dashboard.id)
                }
                Button("Переименовать") {
                    renaming = dashboard
                }
                Button("Дублировать") {
                    model.duplicateAnalyticsDashboard(dashboard.id)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteAnalyticsDashboard(dashboard.id)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { model.selectAnalyticsDashboard(dashboard.id) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-dashboard-\(dashboard.id)")
    }
}

// MARK: - Канвас

/// Канвас дашборда: сетка карточек, режим правки и добавление виджета.
struct AnalyticsDashboardCanvas: View {
    @ObservedObject var model: DeskModel
    var dashboard: AnalyticsDashboard
    var onRequestWidgetPicker: (AnalyticsWidgetPickerTarget) -> Void
    @DeskState private var editing = false

    private var current: AnalyticsDashboard {
        model.analyticsDashboard(dashboard.id) ?? dashboard
    }

    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if current.widgets.isEmpty {
                empty
            } else {
                grid
            }
        }
        .padding(.horizontal, DeskSpacing.page)
        .padding(.top, 4)
        .padding(.bottom, DeskSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("analytics-dashboard")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                model.selectAnalyticsDashboard(nil)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Дашборды")
            .accessibilityIdentifier("analytics-dashboard-back")
            Text(current.title)
                .font(.title2.bold())
                .lineLimit(1)
            Spacer(minLength: 8)
            Toggle("Править", isOn: $editing)
                .toggleStyle(.button)
                .accessibilityIdentifier("analytics-dashboard-edit")
            Button("＋ Виджет") {
                onRequestWidgetPicker(
                    AnalyticsWidgetPickerTarget(dashboardID: current.id, widgetID: nil, current: nil)
                )
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("analytics-add-widget")
        }
    }

    private var empty: some View {
        DeskPlaceholder(
            title: "Пока пусто.",
            systemImage: "square.grid.2x2",
            actionTitle: "＋ Виджет",
            action: {
                onRequestWidgetPicker(
                    AnalyticsWidgetPickerTarget(dashboardID: current.id, widgetID: nil, current: nil)
                )
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("analytics-dashboard-empty")
    }

    private var grid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(current.gridRows.enumerated()), id: \.offset) { _, row in
                    if row.count == 1, row[0].span == .full {
                        card(row[0])
                    } else {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                            ForEach(row) { widget in
                                card(widget)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityIdentifier("analytics-dashboard-grid")
    }

    private func card(_ widget: AnalyticsWidget) -> some View {
        let index = current.widgets.firstIndex(where: { $0.id == widget.id }) ?? 0
        return AnalyticsWidgetCard(
            model: model,
            dashboardID: current.id,
            widget: widget,
            editing: editing,
            canMoveUp: index > 0,
            canMoveDown: index < current.widgets.count - 1,
            onEdit: {
                onRequestWidgetPicker(
                    AnalyticsWidgetPickerTarget(
                        dashboardID: current.id,
                        widgetID: widget.id,
                        current: widget.source
                    )
                )
            },
            onMoveUp: {
                model.moveAnalyticsWidget(widget.id, inDashboard: current.id, by: -1)
            },
            onMoveDown: {
                model.moveAnalyticsWidget(widget.id, inDashboard: current.id, by: 1)
            }
        )
    }
}

// MARK: - Название дашборда

struct AnalyticsDashboardEditor: View {
    @ObservedObject var model: DeskModel
    var dashboard: AnalyticsDashboard
    @Environment(\.dismiss) private var dismiss
    @DeskState private var title: String
    @StateObject private var autosave = DeskAutosave()

    init(model: DeskModel, dashboard: AnalyticsDashboard) {
        self.model = model
        self.dashboard = dashboard
        _title = DeskState(initialValue: dashboard.title)
    }

    private var trimmed: String {
        title.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var validationReason: String? {
        trimmed.isEmpty ? deskLocalized("Впишите название.") : nil
    }

    private var needsSave: Bool {
        guard validationReason == nil else { return false }
        return model.analyticsDashboard(dashboard.id)?.title != trimmed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Название", text: $title)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("analytics-dashboard-title")
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Spacer(minLength: 8)
                DeskAutosaveFeedback(
                    state: autosave.state,
                    canUndo: autosave.canUndo,
                    identifier: "analytics-dashboard",
                    onUndo: { undo() }
                )
                Button("Закрыть") { close() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("analytics-dashboard-close")
            }
        }
        .padding(16)
        .frame(width: 380, height: 150)
        .accessibilityIdentifier("analytics-dashboard-editor")
        .onChange(of: title) { _ in schedule() }
        .onDisappear {
            _ = flush()
            autosave.clearUndo()
        }
    }

    private func schedule() {
        autosave.schedule(
            validation: { validationReason },
            needsSave: { needsSave },
            save: { saveNow() }
        )
    }

    private func saveNow() -> DeskAutosaveOutcome {
        guard validationReason == nil else { return .failed(validationReason ?? "") }
        guard let previous = model.analyticsDashboard(dashboard.id) else { return .saved() }
        var next = previous
        next.title = trimmed
        model.updateAnalyticsDashboard(next)
        let snapshot = DeskAutosaveSnapshot(before: previous, after: next)
        return .saved(undo: {
            let restored = snapshot.undo(current: model.analyticsDashboard(dashboard.id)) { saved in
                model.updateAnalyticsDashboard(saved)
            }
            if restored { title = previous.title }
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

// MARK: - Выбор источника виджета

/// Цель листа «Виджет»: дашборд и, для режима «Изменить», виджет.
/// Каждое открытие листа получает свой токен `openID`: постоянный id
/// (`widgetID ?? "new"`) SwiftUI считает той же презентацией и не открывает
/// лист повторно.
struct AnalyticsWidgetPickerTarget: Identifiable {
    let openID: UUID
    var dashboardID: String
    var widgetID: String?
    var current: AnalyticsWidgetSource?

    init(dashboardID: String, widgetID: String?, current: AnalyticsWidgetSource?) {
        self.openID = UUID()
        self.dashboardID = dashboardID
        self.widgetID = widgetID
        self.current = current
    }

    var id: UUID {
        openID
    }
}

/// Лист выбора отчёта или диаграммы для виджета.
struct AnalyticsWidgetPicker: View {
    @ObservedObject var model: DeskModel
    var target: AnalyticsWidgetPickerTarget
    var onPick: (AnalyticsWidgetSource) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            Text("Виджет")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            List {
                Section("Отчёты") {
                    if model.analyticsReports.isEmpty {
                        Text("Пока пусто.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.analyticsReports) { report in
                        row(
                            title: report.title,
                            detail: model.analyticsSourceTitle(report.source),
                            source: .report(report.id)
                        )
                    }
                }
                Section("Диаграммы") {
                    if model.analyticsCharts.isEmpty {
                        Text("Пока пусто.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.analyticsCharts) { chart in
                        row(
                            title: chart.title.isEmpty ? chart.kind.title : chart.title,
                            detail: chart.kind.title,
                            source: .chart(chart.id)
                        )
                    }
                }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Spacer(minLength: 8)
                Button("Закрыть") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("analytics-widget-picker-close")
            }
            .padding(12)
        }
        .frame(width: 460, height: 520)
        .accessibilityIdentifier("analytics-widget-picker")
    }

    private func row(title: String, detail: String, source: AnalyticsWidgetSource) -> some View {
        Button {
            onPick(source)
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if target.current == source {
                    Image(systemName: "checkmark")
                        .font(.caption)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(
            "analytics-widget-source-\(source.kind.rawValue)-\(source.id)"
        )
    }
}
