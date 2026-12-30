import AvedoCore
import SwiftUI

/// Раздел «Статистика»: сегмент «Отчёты / Дашборды», поиск, создание и
/// постоянная рабочая область из списка слева и содержимого справа.
struct AnalyticsReportsView: View {
    @ObservedObject var model: AvedoModel
    @AvedoState private var mode: AnalyticsMode = .reports
    @AvedoState private var query = ""
    @AvedoState private var pendingEditID: String?

    private enum AnalyticsMode: Hashable {
        case reports
        case dashboards
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            toolbar
            workspace
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Тулбар

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Раздел", selection: $mode) {
                Text("Отчёты").tag(AnalyticsMode.reports)
                Text("Дашборды").tag(AnalyticsMode.dashboards)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            .accessibilityIdentifier("analytics-mode")
            .onChange(of: mode) { _ in
                query = ""
            }
            Spacer(minLength: 8)
            searchField
            Button {
                createItem()
            } label: {
                Text(LocalizedStringKey(addTitle))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .accessibilityIdentifier("analytics-add")
        }
        .padding(.horizontal, AvedoSpacing.page)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    private var addTitle: String {
        mode == .reports ? "＋ Отчёт" : "＋ Дашборд"
    }

    private var searchPrompt: String {
        mode == .reports ? "Поиск отчётов" : "Поиск дашбордов"
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("", text: $query, prompt: Text(LocalizedStringKey(searchPrompt)))
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .accessibilityLabel(LocalizedStringKey(searchPrompt))
                .accessibilityIdentifier("analytics-search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Очистить поиск")
                .accessibilityIdentifier("analytics-search-clear")
            }
        }
        .padding(.horizontal, 8)
        .frame(width: 200, height: 26)
        .background(
            Color(nsColor: .textBackgroundColor),
            in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        }
    }

    private func createItem() {
        switch mode {
        case .reports:
            let report = model.createAnalyticsReport()
            pendingEditID = report.id
        case .dashboards:
            model.createAnalyticsDashboard()
        }
    }

    // MARK: - Рабочая область

    private var workspace: some View {
        HStack(spacing: 0) {
            listPane
                .frame(width: 236)
            Divider()
            contentPane
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
        }
        .padding(.horizontal, AvedoSpacing.page)
        .padding(.bottom, AvedoSpacing.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Список слева

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredReports: [AnalyticsReport] {
        guard !trimmedQuery.isEmpty else { return model.analyticsReports }
        return model.analyticsReports.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var filteredDashboards: [AnalyticsDashboard] {
        guard !trimmedQuery.isEmpty else { return model.analyticsDashboards }
        return model.analyticsDashboards.filter {
            $0.title.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    private var activeReport: AnalyticsReport? {
        if let selected = model.analyticsSelectedReport {
            return selected
        }
        return filteredReports.first ?? model.analyticsReports.first
    }

    private var activeDashboard: AnalyticsDashboard? {
        if let selected = model.analyticsSelectedDashboard {
            return selected
        }
        return filteredDashboards.first ?? model.analyticsDashboards.first
    }

    private var listPane: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                switch mode {
                case .reports:
                    if filteredReports.isEmpty {
                        emptyListText
                    } else {
                        ForEach(filteredReports) { report in
                            reportRow(report)
                        }
                    }
                case .dashboards:
                    if filteredDashboards.isEmpty {
                        emptyListText
                    } else {
                        ForEach(filteredDashboards) { dashboard in
                            dashboardRow(dashboard)
                        }
                    }
                }
            }
            .padding(6)
        }
        .background(Color.primary.opacity(0.035))
        .accessibilityIdentifier(mode == .reports ? "analytics-reports" : "analytics-dashboards")
    }

    private var emptyListText: some View {
        Text(LocalizedStringKey(trimmedQuery.isEmpty ? "Пока пусто." : "Ничего не найдено."))
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reportRow(_ report: AnalyticsReport) -> some View {
        let selected = activeReport?.id == report.id
        return Button {
            pendingEditID = nil
            model.selectAnalyticsReport(report.id)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "chart.bar")
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(report.title.isEmpty ? deskLocalized("Новый отчёт") : report.title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                    Text(verbatim: reportSubtitle(report))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                selected ? Color.accentColor.opacity(0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-report-\(report.id)")
    }

    private func reportSubtitle(_ report: AnalyticsReport) -> String {
        let source = model.analyticsSourceTitle(report.source)
        let rows = model.analyticsRowCount(for: report)
        return "\(source) · \(AnalyticsPlural.rows(rows))"
    }

    private func dashboardRow(_ dashboard: AnalyticsDashboard) -> some View {
        let selected = activeDashboard?.id == dashboard.id
        return Button {
            model.selectAnalyticsDashboard(dashboard.id)
        } label: {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(dashboard.title)
                        .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.accentColor : Color.primary)
                        .lineLimit(1)
                    Text(verbatim: AnalyticsPlural.widgets(dashboard.widgets.count))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                selected ? Color.accentColor.opacity(0.13) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-dashboard-\(dashboard.id)")
    }

    // MARK: - Содержимое справа

    @ViewBuilder
    private var contentPane: some View {
        switch mode {
        case .reports:
            if let report = activeReport {
                AnalyticsReportView(
                    model: model,
                    report: report,
                    startsEditing: pendingEditID == report.id
                )
                .id(report.id)
                .onAppear { pendingEditID = nil }
            } else {
                AvedoPlaceholder(title: "Пока пусто.", systemImage: "chart.bar")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .dashboards:
            if let dashboard = activeDashboard {
                AnalyticsDashboardsView(model: model, dashboard: dashboard)
                    .id(dashboard.id)
            } else {
                AvedoPlaceholder(title: "Пока пусто.", systemImage: "square.grid.2x2")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
