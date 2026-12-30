import AvedoCore
import SwiftUI

/// Отчёт: шапка с названием, чипом источника и действиями, вкладки
/// «Таблица | Диаграммы», таблица с закреплённой шапкой и блок диаграмм.
struct AnalyticsReportView: View {
    @ObservedObject var model: AvedoModel
    var report: AnalyticsReport
    @AvedoState private var editing: Bool
    @AvedoState private var sortField: String?
    @AvedoState private var sortDirection: AnalyticsSortDirection
    @AvedoState private var editingChart: AnalyticsChart?
    @AvedoState private var tab: ReportTab = .table

    private enum ReportTab: Hashable {
        case table
        case charts
    }

    init(model: AvedoModel, report: AnalyticsReport, startsEditing: Bool = false) {
        self.model = model
        self.report = report
        _editing = AvedoState(initialValue: startsEditing)
        _sortField = AvedoState(initialValue: report.sort.first?.field)
        _sortDirection = AvedoState(initialValue: report.sort.first?.direction ?? .ascending)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 10)
            tabsBar
            contentScroll
        }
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

    // MARK: - Шапка

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(report.title.isEmpty ? deskLocalized("Новый отчёт") : report.title)
                .font(.system(size: 18, weight: .bold))
                .lineLimit(1)
                .truncationMode(.tail)
            Text(verbatim: model.analyticsSourceTitle(report.source))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Color.primary.opacity(0.035),
                    in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
                }
            Spacer(minLength: 8)
            Button {
                editing = true
            } label: {
                Label("Изменить", systemImage: "pencil")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("analytics-report-edit")
            EllipsisMenu(
                label: "Действия с отчётом",
                identifier: "analytics-report-menu-\(report.id)"
            ) {
                Button("Дублировать") {
                    model.duplicateAnalyticsReport(report.id)
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteAnalyticsReport(report.id)
                }
            }
        }
    }

    private var tabsBar: some View {
        HStack {
            Picker("Вид", selection: $tab) {
                Text("Таблица").tag(ReportTab.table)
                Text("Диаграммы").tag(ReportTab.charts)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 170)
            .accessibilityIdentifier("analytics-report-tabs")
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 10)
    }

    // MARK: - Прокрутка

    private var contentScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if tab == .table {
                    tableBlock
                }
                chartsBlock
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Таблица

    @ViewBuilder
    private var tableBlock: some View {
        let table = model.analyticsTable(for: shownReport)
        if let empty = AnalyticsTableState.emptyTitle(for: table) {
            AvedoPlaceholder(title: empty)
                .frame(maxWidth: .infinity, minHeight: 160)
                .analyticsCard()
                .accessibilityIdentifier("analytics-table")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                AnalyticsDataTableView(
                    table: table,
                    sortField: sortField,
                    sortDirection: sortDirection,
                    onSort: sort,
                    maxHeight: 258
                )
                Divider()
                HStack(spacing: 10) {
                    Text(verbatim: String(format: deskLocalized("Строк: %d"), table.totalRows))
                    Spacer(minLength: 8)
                    Text(
                        verbatim: String(
                            format: deskLocalized("Источник: %@"),
                            model.analyticsSourceTitle(report.source)
                        )
                    )
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }
            .analyticsCard(padding: 0)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("analytics-table")
        }
    }

    private func sort(_ field: String) {
        if sortField == field {
            sortDirection = sortDirection == .ascending ? .descending : .ascending
        } else {
            sortField = field
            sortDirection = .ascending
        }
    }

    // MARK: - Диаграммы отчёта

    private var chartsBlock: some View {
        let charts = model.analyticsCharts(forReport: report.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Диаграммы")
                    .font(.system(size: 13, weight: .semibold))
                if !charts.isEmpty {
                    Text(verbatim: "\(charts.count)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
                        )
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
                        }
                }
                Spacer(minLength: 4)
                Button {
                    if let chart = model.createAnalyticsChart(reportID: report.id) {
                        editingChart = chart
                    }
                } label: {
                    Label("Диаграмма", systemImage: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("analytics-add-chart")
            }
            if charts.isEmpty {
                Text("Пока пусто.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 4)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 280, maximum: 420), spacing: 10)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    ForEach(charts) { chart in
                        AnalyticsChartCard(
                            model: model,
                            chart: chart,
                            large: tab == .charts,
                            onEdit: { editingChart = chart },
                            onDelete: { model.deleteAnalyticsChart(chart.id) }
                        )
                    }
                }
            }
        }
        .padding(.top, 8)
        .padding(.bottom, 8)
        .accessibilityIdentifier("analytics-charts")
    }
}
