import DeskCore
import SwiftUI

/// Карточка виджета на канвасе дашборда: название, меню и данные
/// текущего отчёта или диаграммы.
struct AnalyticsWidgetCard: View {
    @ObservedObject var model: DeskModel
    var dashboardID: String
    var widget: AnalyticsWidget
    var editing: Bool
    var canMoveUp: Bool
    var canMoveDown: Bool
    var onEdit: () -> Void
    var onMoveUp: () -> Void
    var onMoveDown: () -> Void

    private var minHeight: CGFloat {
        switch widget.height {
        case .small: 140
        case .medium: 220
        case .large: 340
        }
    }

    private var spanBinding: Binding<AnalyticsWidgetSpan> {
        Binding(
            get: { widget.span },
            set: { model.setAnalyticsWidgetSpan($0, for: widget.id, inDashboard: dashboardID) }
        )
    }

    private var heightBinding: Binding<AnalyticsWidgetHeight> {
        Binding(
            get: { widget.height },
            set: { model.setAnalyticsWidgetHeight($0, for: widget.id, inDashboard: dashboardID) }
        )
    }

    var body: some View {
        let result = model.analyticsWidgetResult(for: widget)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(result.title)
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                menu
            }
            content(result)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-widget-\(widget.id)")
    }

    private var menu: some View {
        EllipsisMenu(
            label: "Действия с виджетом",
            identifier: "analytics-widget-menu-\(widget.id)"
        ) {
            Button("Изменить") { onEdit() }
            Button("Дублировать") {
                model.duplicateAnalyticsWidget(widget.id, inDashboard: dashboardID)
            }
            Button("Удалить", role: .destructive) {
                model.deleteAnalyticsWidget(widget.id, inDashboard: dashboardID)
            }
            if editing {
                Divider()
                Picker("Ширина", selection: spanBinding) {
                    ForEach(AnalyticsWidgetSpan.allCases, id: \.self) { span in
                        Text(span.title).tag(span)
                    }
                }
                Picker("Высота", selection: heightBinding) {
                    ForEach(AnalyticsWidgetHeight.allCases, id: \.self) { height in
                        Text(height.title).tag(height)
                    }
                }
                Divider()
                Button("Выше") { onMoveUp() }
                    .disabled(!canMoveUp)
                Button("Ниже") { onMoveDown() }
                    .disabled(!canMoveDown)
            }
        }
    }

    @ViewBuilder
    private func content(_ result: AnalyticsWidgetResult) -> some View {
        if let title = result.status.title {
            Text(LocalizedStringKey(title))
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("analytics-widget-state")
        } else if let table = result.table {
            AnalyticsWidgetTableView(table: table)
        } else if let chart = result.chart {
            AnalyticsChartContentView(result: chart)
        }
    }
}

/// Компактная таблица отчёта внутри виджета: заголовки колонок и строки
/// в собственной прокрутке, без пояснений.
private struct AnalyticsWidgetTableView: View {
    var table: AnalyticsTable

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    ForEach(table.columns.indices, id: \.self) { index in
                        let column = table.columns[index]
                        Text(column.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(maxWidth: .infinity, alignment: alignment(column))
                    }
                }
                .padding(.vertical, 4)
                Divider()
                ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 8) {
                        ForEach(table.columns.indices, id: \.self) { index in
                            let column = table.columns[index]
                            Text(cellText(row.value(at: index)))
                                .font(.callout)
                                .monospacedDigit()
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .frame(maxWidth: .infinity, alignment: alignment(column))
                        }
                    }
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
        .accessibilityIdentifier("analytics-widget-table")
    }

    private func cellText(_ value: AnalyticsValue) -> String {
        guard !value.isEmpty else { return "—" }
        return value.displayText
    }

    private func alignment(_ column: AnalyticsColumn) -> Alignment {
        column.type.isNumeric ? .trailing : .leading
    }
}
