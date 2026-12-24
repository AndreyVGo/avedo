import DeskCore
import SwiftUI

/// Раздел «Статистика»: два режима — отчёты и дашборды.
struct AnalyticsReportsView: View {
    @ObservedObject var model: DeskModel
    @DeskState private var mode: AnalyticsMode = .reports
    @DeskState private var pendingEditID: String?

    private enum AnalyticsMode: Hashable {
        case reports
        case dashboards
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            modePicker
            switch mode {
            case .reports:
                reportsBody
            case .dashboards:
                AnalyticsDashboardsView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var modePicker: some View {
        HStack(spacing: 12) {
            Picker("Раздел", selection: $mode) {
                Text("Отчёты").tag(AnalyticsMode.reports)
                Text("Дашборды").tag(AnalyticsMode.dashboards)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .accessibilityIdentifier("analytics-mode")
            Spacer(minLength: 8)
        }
        .padding(.horizontal, DeskSpacing.page)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var reportsBody: some View {
        if let report = model.analyticsSelectedReport {
            AnalyticsReportView(
                model: model,
                report: report,
                startsEditing: pendingEditID == report.id
            )
            .id(report.id)
            .onAppear { pendingEditID = nil }
        } else {
            list
        }
    }

    private var list: some View {
        DirectoryScaffold(
            items: model.analyticsReports,
            controls: { controls },
            header: { headerRow },
            row: { report in
                row(report)
            },
            empty: {
                DirectoryEmptyState(title: "Пока пусто.", systemImage: "chart.bar")
            }
        )
        .accessibilityIdentifier("analytics-reports")
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button("＋ Отчёт") {
                let report = model.createAnalyticsReport()
                pendingEditID = report.id
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("analytics-add")
            Spacer(minLength: 8)
        }
    }

    private var headerRow: some View {
        HStack(spacing: 12) {
            DirectoryHeaderCell("Отчёт")
            DirectoryHeaderCell("Источник", width: 160)
            DirectoryHeaderCell("Строк", width: 64, alignment: .trailing)
            DirectoryHeaderCell("Изменён", width: 150, alignment: .trailing)
            DirectoryHeaderCell("", width: 24, alignment: .center)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func row(_ report: AnalyticsReport) -> some View {
        let rows = model.analyticsTable(for: report).totalRows
        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(report.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(model.analyticsSourceTitle(report.source))
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 160, alignment: .leading)
            Text("\(rows)")
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            modifiedText(report)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 150, alignment: .trailing)
            EllipsisMenu(label: "Действия с \(report.title)", identifier: "analytics-report-menu-\(report.id)") {
                Button("Открыть") {
                    model.selectAnalyticsReport(report.id)
                }
                Button("Дублировать") {
                    if let copy = model.duplicateAnalyticsReport(report.id) {
                        pendingEditID = copy.id
                    }
                }
                Divider()
                Button("Удалить", role: .destructive) {
                    model.deleteAnalyticsReport(report.id)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture { model.selectAnalyticsReport(report.id) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-report-\(report.id)")
    }

    @ViewBuilder
    private func modifiedText(_ report: AnalyticsReport) -> some View {
        if let modified = report.modified {
            Text(Date(timeIntervalSince1970: modified), format: .dateTime.day().month().hour().minute())
        } else {
            Text("—")
        }
    }
}
