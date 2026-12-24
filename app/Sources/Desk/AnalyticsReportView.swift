import DeskCore
import SwiftUI

/// Отчёт: таблица по колонкам отчёта, сортировка кликом по заголовку
/// и диаграммы этого отчёта под таблицей.
struct AnalyticsReportView: View {
    @ObservedObject var model: DeskModel
    var report: AnalyticsReport
    @DeskState private var editing: Bool
    @DeskState private var sortField: String?
    @DeskState private var sortDirection: AnalyticsSortDirection
    @DeskState private var editingChart: AnalyticsChart?

    init(model: DeskModel, report: AnalyticsReport, startsEditing: Bool = false) {
        self.model = model
        self.report = report
        _editing = DeskState(initialValue: startsEditing)
        _sortField = DeskState(initialValue: report.sort.first?.field)
        _sortDirection = DeskState(initialValue: report.sort.first?.direction ?? .ascending)
    }

    var body: some View {
        let table = model.analyticsTable(for: shownReport)
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    content(table)
                    chartsSection
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityIdentifier("analytics-table")
        }
        .padding(.horizontal, DeskSpacing.page)
        .padding(.top, 4)
        .padding(.bottom, DeskSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .sheet(isPresented: $editing) {
            AnalyticsReportEditor(
                model: model,
                report: model.analyticsReport(report.id) ?? report
            )
        }
        .sheet(item: $editingChart) { chart in
            AnalyticsChartEditor(model: model, chart: chart)
                .id(chart.id)
        }
        .accessibilityIdentifier("analytics-report")
    }

    /// Отчёт с сортировкой, выбранной кликом. Сохранённый отчёт не меняется.
    private var shownReport: AnalyticsReport {
        var shown = report
        if let sortField {
            shown.sort = [AnalyticsSort(field: sortField, direction: sortDirection)]
        }
        return shown
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                model.selectAnalyticsReport(nil)
            } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Отчёты")
            .accessibilityIdentifier("analytics-report-back")
            Text(report.title)
                .font(.title2.bold())
                .lineLimit(1)
            Text(model.analyticsSourceTitle(report.source))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Изменить") {
                editing = true
            }
            .accessibilityIdentifier("analytics-report-edit")
        }
    }

    // MARK: - Таблица

    @ViewBuilder
    private func content(_ table: AnalyticsTable) -> some View {
        if table.issues.contains(where: isUnknownSource) {
            DeskPlaceholder(title: "Нет источника.")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if table.columns.isEmpty, table.totalRows > 0 {
            DeskPlaceholder(title: "Нет поля.")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else if table.rows.isEmpty {
            DeskPlaceholder(title: "Нет данных.")
                .frame(maxWidth: .infinity, minHeight: 160)
        } else {
            headerRow(table.columns)
            Divider()
            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                rowView(row, columns: table.columns)
                Divider()
            }
        }
    }

    private func isUnknownSource(_ issue: AnalyticsIssue) -> Bool {
        if case .unknownSource = issue { return true }
        return false
    }

    private func headerRow(_ columns: [AnalyticsColumn]) -> some View {
        HStack(spacing: 12) {
            ForEach(columns.indices, id: \.self) { index in
                let column = columns[index]
                sized(
                    Button {
                        sort(column.field)
                    } label: {
                        HStack(spacing: 4) {
                            Text(column.title)
                                .lineLimit(1)
                            if sortField == column.field {
                                Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                        }
                    }
                    .buttonStyle(.plain),
                    column: column
                )
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.vertical, 6)
    }

    private func rowView(_ row: AnalyticsRow, columns: [AnalyticsColumn]) -> some View {
        HStack(spacing: 12) {
            ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                sized(
                    Text(cellText(row.value(at: index), column: column))
                        .font(.callout)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail),
                    column: column
                )
            }
        }
        .padding(.vertical, 5)
        .contentShape(Rectangle())
        .accessibilityIdentifier("analytics-row-\(row.recordID)")
    }

    private func sort(_ field: String) {
        if sortField == field {
            sortDirection = sortDirection == .ascending ? .descending : .ascending
        } else {
            sortField = field
            sortDirection = .ascending
        }
    }

    private func cellText(_ value: AnalyticsValue, column: AnalyticsColumn) -> String {
        guard !value.isEmpty else { return "—" }
        return value.displayText
    }

    @ViewBuilder
    private func sized<Content: View>(_ content: Content, column: AnalyticsColumn) -> some View {
        if let width = width(column) {
            content.frame(width: width, alignment: alignment(column))
        } else {
            content.frame(maxWidth: .infinity, alignment: alignment(column))
        }
    }

    private func width(_ column: AnalyticsColumn) -> CGFloat? {
        switch column.type {
        case .text, .multiReference:
            nil
        case .number, .money:
            110
        case .date:
            120
        case .bool:
            80
        case .choice, .reference:
            160
        }
    }

    private func alignment(_ column: AnalyticsColumn) -> Alignment {
        column.type.isNumeric ? .trailing : .leading
    }

    // MARK: - Диаграммы отчёта

    private var chartsSection: some View {
        let charts = model.analyticsCharts(forReport: report.id)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Диаграммы")
                    .font(.headline)
                Spacer(minLength: 4)
                Button("＋ Диаграмма") {
                    if let chart = model.createAnalyticsChart(reportID: report.id) {
                        editingChart = chart
                    }
                }
                .accessibilityIdentifier("analytics-add-chart")
            }
            if charts.isEmpty {
                Text("Пока пусто.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 12)],
                    alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(charts) { chart in
                        AnalyticsChartCard(
                            model: model,
                            chart: chart,
                            onEdit: { editingChart = chart },
                            onDelete: { model.deleteAnalyticsChart(chart.id) }
                        )
                    }
                }
            }
        }
        .padding(.top, 20)
        .padding(.bottom, 8)
        .accessibilityIdentifier("analytics-charts")
    }
}
