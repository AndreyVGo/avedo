import AvedoCore
import SwiftUI

/// Карточка виджета на канвасе дашборда: название, меню, данные текущего
/// отчёта или диаграммы и встроенные ручки ширины, высоты, порядка,
/// дублирования и удаления в режиме «Править».
struct AnalyticsWidgetCard: View {
    @ObservedObject var model: AvedoModel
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
        case .small: 128
        case .medium: 208
        case .large: 300
        }
    }

    private var tableMaxHeight: CGFloat {
        switch widget.height {
        case .small: 51
        case .medium: 105
        case .large: 186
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
            HStack(spacing: 6) {
                if editing {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(result.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                if !editing {
                    menu
                }
            }
            if editing {
                editBar
            }
            content(result)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .topLeading)
        .analyticsCard(editing: editing)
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
        }
    }

    private var editBar: some View {
        HStack(spacing: 5) {
            Picker("Ширина", selection: spanBinding) {
                Text("½").tag(AnalyticsWidgetSpan.half)
                Text("1").tag(AnalyticsWidgetSpan.full)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 76)
            .help("Ширина")
            .accessibilityLabel("Ширина")
            .accessibilityIdentifier("analytics-widget-span-\(widget.id)")
            Picker("Высота", selection: heightBinding) {
                ForEach(AnalyticsWidgetHeight.allCases, id: \.self) { height in
                    Text(height.title).tag(height)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .controlSize(.small)
            .frame(width: 96)
            .help("Высота")
            .accessibilityLabel("Высота")
            .accessibilityIdentifier("analytics-widget-height-\(widget.id)")
            Spacer(minLength: 4)
            editButton(
                systemImage: "arrow.up",
                label: "Выше",
                identifier: "analytics-widget-up-\(widget.id)",
                disabled: !canMoveUp,
                action: onMoveUp
            )
            editButton(
                systemImage: "arrow.down",
                label: "Ниже",
                identifier: "analytics-widget-down-\(widget.id)",
                disabled: !canMoveDown,
                action: onMoveDown
            )
            editButton(
                systemImage: "doc.on.doc",
                label: "Дублировать",
                identifier: "analytics-widget-copy-\(widget.id)",
                disabled: false,
                action: {
                    model.duplicateAnalyticsWidget(widget.id, inDashboard: dashboardID)
                }
            )
            editButton(
                systemImage: "trash",
                label: "Удалить",
                identifier: "analytics-widget-delete-\(widget.id)",
                disabled: false,
                action: {
                    model.deleteAnalyticsWidget(widget.id, inDashboard: dashboardID)
                }
            )
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 0.5)
        }
    }

    private func editButton(
        systemImage: String,
        label: String,
        identifier: String,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12))
                .frame(width: 22, height: 22)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .disabled(disabled)
        .help(LocalizedStringKey(label))
        .accessibilityLabel(LocalizedStringKey(label))
        .accessibilityIdentifier(identifier)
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
            AnalyticsDataTableView(
                table: table,
                compact: true,
                maxHeight: tableMaxHeight,
                identifier: "analytics-widget-table"
            )
        } else if let chart = result.chart {
            AnalyticsChartContentView(result: chart)
        }
    }
}
