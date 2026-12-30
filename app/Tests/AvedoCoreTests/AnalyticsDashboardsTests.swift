import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct AnalyticsDashboardsTests {
    private func model(store: TestAvedoStore) -> AvedoModel {
        AvedoModel(snapshot: .sample(), store: store)
    }

    // MARK: - Дашборды

    @Test func createDashboardSelectsItAndPersists() {
        let store = TestAvedoStore()
        let model = model(store: store)

        let dashboard = model.createAnalyticsDashboard()

        #expect(!dashboard.id.isEmpty)
        #expect(dashboard.title == deskLocalized("Новый дашборд"))
        #expect(dashboard.widgets.isEmpty)
        #expect(model.analyticsDashboards.map(\.id) == [dashboard.id])
        #expect(model.analyticsSelectedDashboardID == dashboard.id)
        #expect(model.analyticsSelectedDashboard?.id == dashboard.id)
        #expect(store.analyticsSaves == 1)
        #expect(store.analyticsFile.selectedDashboard == dashboard.id)
        #expect(store.analyticsFile.dashboards.map(\.id) == [dashboard.id])
    }

    @Test func updateDashboardKeepsExtrasAndPersists() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        var dashboard = model.createAnalyticsDashboard()
        dashboard.title = "День"
        dashboard.extras = ["period": .string("week")]

        model.updateAnalyticsDashboard(dashboard)

        let saved = try #require(model.analyticsDashboard(dashboard.id))
        #expect(saved.title == "День")
        #expect(saved.extras["period"] == .string("week"))
        #expect(store.analyticsFile.dashboards.first?.title == "День")
    }

    @Test func duplicateDashboardCopiesWidgetsWithNewIDs() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let dashboard = model.createAnalyticsDashboard(title: "Первый")
        let first = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))
        let second = try #require(
            model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id)
        )
        var sized = second
        sized.span = .full
        sized.height = .large
        model.updateAnalyticsWidget(sized, inDashboard: dashboard.id)

        let copy = try #require(model.duplicateAnalyticsDashboard(dashboard.id))

        #expect(copy.id != dashboard.id)
        #expect(copy.title == String(format: deskLocalized("Копия: %@"), "Первый"))
        #expect(copy.widgets.count == 2)
        #expect(copy.widgets.map(\.source) == [.report(report.id), .report(report.id)])
        #expect(copy.widgets.map(\.id) != [first.id, second.id])
        #expect(Set(copy.widgets.map(\.id)).count == 2)
        #expect(copy.widgets[1].span == .full)
        #expect(copy.widgets[1].height == .large)
        #expect(model.analyticsSelectedDashboardID == copy.id)
        #expect(model.analyticsDashboards.count == 2)
    }

    @Test func deleteDashboardClearsSelection() {
        let store = TestAvedoStore()
        let model = model(store: store)
        let first = model.createAnalyticsDashboard(title: "Первый")
        let second = model.createAnalyticsDashboard(title: "Второй")
        model.selectAnalyticsDashboard(first.id)

        model.deleteAnalyticsDashboard(first.id)

        #expect(model.analyticsDashboards.map(\.id) == [second.id])
        #expect(model.analyticsSelectedDashboardID == nil)
        #expect(model.analyticsSelectedDashboard == nil)
        #expect(store.analyticsFile.dashboards.map(\.id) == [second.id])

        model.deleteAnalyticsDashboard("dashboard-нет")
        #expect(model.analyticsDashboards.map(\.id) == [second.id])
    }

    @Test func selectionIsSavedAndUnknownSelectionClearsView() {
        let store = TestAvedoStore()
        let model = model(store: store)
        let dashboard = model.createAnalyticsDashboard()

        model.selectAnalyticsDashboard(nil)
        #expect(model.analyticsSelectedDashboard == nil)
        #expect(store.analyticsFile.selectedDashboard == nil)

        model.selectAnalyticsDashboard(dashboard.id)
        #expect(store.analyticsFile.selectedDashboard == dashboard.id)

        model.selectAnalyticsDashboard("dashboard-нет")
        #expect(model.analyticsSelectedDashboardID == nil)
        #expect(model.analyticsSelectedDashboard == nil)
    }

    @Test func dashboardsSurviveRestart() throws {
        let store = TestAvedoStore()
        let first = model(store: store)
        let report = first.createAnalyticsReport(title: "Задачи")
        var chart = try #require(first.createAnalyticsChart(reportID: report.id, kind: .kpi))
        chart.title = "Счётчик"
        first.saveAnalyticsChart(chart)
        let dashboard = first.createAnalyticsDashboard(title: "День")
        let table = try #require(first.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))
        let counter = try #require(first.addAnalyticsWidget(.chart(chart.id), toDashboard: dashboard.id))
        first.setAnalyticsWidgetSpan(.full, for: counter.id, inDashboard: dashboard.id)
        first.setAnalyticsWidgetHeight(.large, for: counter.id, inDashboard: dashboard.id)

        let second = model(store: store)

        let restored = try #require(second.analyticsDashboard(dashboard.id))
        #expect(restored.title == "День")
        #expect(restored.widgets.map(\.id) == [table.id, counter.id])
        #expect(restored.widgets.map(\.source) == [.report(report.id), .chart(chart.id)])
        #expect(restored.widgets[1].span == .full)
        #expect(restored.widgets[1].height == .large)
        #expect(second.analyticsSelectedDashboardID == dashboard.id)
        #expect(second.analyticsSelectedDashboard?.id == dashboard.id)
    }

    @Test func dashboardChangesStayOutOfTaskUndoAndSnapshot() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let cards = model.cards
        let baseline = store.fullSaves
        let baselineSnapshot = store.snapshot
        let report = model.createAnalyticsReport()
        let dashboard = model.createAnalyticsDashboard()
        _ = model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id)
        model.duplicateAnalyticsDashboard(dashboard.id)
        model.deleteAnalyticsDashboard(dashboard.id)

        #expect(model.canUndo == false)
        #expect(model.cards == cards)
        #expect(store.fullSaves == baseline)
        #expect(store.snapshot == baselineSnapshot)
    }

    @Test func firstDashboardChangeReplacesRawDashboardsPlaceholder() throws {
        let store = TestAvedoStore()
        store.analyticsFile = AnalyticsFile(
            extras: ["dashboards": .array([.object(["title": .string("Без id")])])]
        )
        let model = model(store: store)

        let dashboard = model.createAnalyticsDashboard()

        #expect(model.analyticsDashboards.map(\.id) == [dashboard.id])
        #expect(store.analyticsFile.dashboards.map(\.id) == [dashboard.id])
        #expect(store.analyticsFile.extras["dashboards"] == nil)
    }

    // MARK: - Виджеты

    @Test func widgetFromReportOrChartUsesExistingSource() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let chart = try #require(model.createAnalyticsChart(reportID: report.id))
        var savedChart = chart
        savedChart.title = "Нагрузка"
        model.saveAnalyticsChart(savedChart)
        let dashboard = model.createAnalyticsDashboard()

        let fromReport = try #require(
            model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id)
        )
        let fromChart = try #require(
            model.addAnalyticsWidget(.chart(savedChart.id), toDashboard: dashboard.id)
        )

        #expect(fromReport.span == .half)
        #expect(fromReport.height == .medium)
        #expect(fromReport.source == .report(report.id))
        #expect(fromChart.source == .chart(savedChart.id))
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [fromReport.id, fromChart.id])
        #expect(model.analyticsWidget(fromReport.id, inDashboard: dashboard.id) == fromReport)
        #expect(store.analyticsFile.dashboards.first?.widgets.map(\.id) == [fromReport.id, fromChart.id])
    }

    @Test func widgetRequiresExistingSource() {
        let store = TestAvedoStore()
        let model = model(store: store)
        let dashboard = model.createAnalyticsDashboard()
        let saves = store.analyticsSaves

        #expect(model.addAnalyticsWidget(.report("report-нет"), toDashboard: dashboard.id) == nil)
        #expect(model.addAnalyticsWidget(.chart("chart-нет"), toDashboard: dashboard.id) == nil)
        #expect(model.addAnalyticsWidget(.report("report-нет"), toDashboard: "dashboard-нет") == nil)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).isEmpty)
        #expect(store.analyticsSaves == saves)

        let report = model.createAnalyticsReport()
        let widget = model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id)
        model.setAnalyticsWidgetSource(
            .chart("chart-нет"),
            for: widget?.id ?? "",
            inDashboard: dashboard.id
        )
        #expect(model.analyticsWidget(widget?.id ?? "", inDashboard: dashboard.id)?.source == .report(report.id))
    }

    @Test func widgetsCanBeDuplicatedReorderedAndDeleted() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let dashboard = model.createAnalyticsDashboard()
        let first = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))
        let second = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))
        let third = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))

        let copy = try #require(model.duplicateAnalyticsWidget(second.id, inDashboard: dashboard.id))
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [first.id, second.id, copy.id, third.id])

        #expect(model.moveAnalyticsWidget(third.id, inDashboard: dashboard.id, by: -1))
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [first.id, second.id, third.id, copy.id])
        #expect(model.moveAnalyticsWidget(first.id, inDashboard: dashboard.id, by: -1) == false)
        #expect(model.moveAnalyticsWidget(copy.id, inDashboard: dashboard.id, by: 1) == false)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [first.id, second.id, third.id, copy.id])

        model.deleteAnalyticsWidget(second.id, inDashboard: dashboard.id)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [first.id, third.id, copy.id])
        #expect(store.analyticsFile.dashboards.first?.widgets.map(\.id) == [first.id, third.id, copy.id])

        model.deleteAnalyticsWidget("widget-нет", inDashboard: dashboard.id)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).count == 3)
    }

    @Test func widgetSpanAndHeightAreSaved() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))
        let saves = store.analyticsSaves

        model.setAnalyticsWidgetSpan(.full, for: widget.id, inDashboard: dashboard.id)
        model.setAnalyticsWidgetHeight(.small, for: widget.id, inDashboard: dashboard.id)
        model.setAnalyticsWidgetSpan(.full, for: widget.id, inDashboard: dashboard.id)

        #expect(store.analyticsSaves == saves + 2)
        let saved = try #require(model.analyticsWidget(widget.id, inDashboard: dashboard.id))
        #expect(saved.span == .full)
        #expect(saved.height == .small)
        #expect(store.analyticsFile.dashboards.first?.widgets.first?.span == .full)
        #expect(store.analyticsFile.dashboards.first?.widgets.first?.height == .small)

        let reloaded = self.model(store: store)
        let restored = try #require(reloaded.analyticsWidget(widget.id, inDashboard: dashboard.id))
        #expect(restored.span == .full)
        #expect(restored.height == .small)
    }

    @Test func widgetSourceCanBeChanged() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let chart = try #require(model.createAnalyticsChart(reportID: report.id, kind: .kpi))
        model.saveAnalyticsChart(chart)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))

        model.setAnalyticsWidgetSource(.chart(chart.id), for: widget.id, inDashboard: dashboard.id)

        #expect(model.analyticsWidget(widget.id, inDashboard: dashboard.id)?.source == .chart(chart.id))
        #expect(store.analyticsFile.dashboards.first?.widgets.first?.source == .chart(chart.id))
    }

    @Test func widgetPickAddsWidgetTwiceInARow() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let dashboard = model.createAnalyticsDashboard()

        // Первый лист «Виджет»: новый виджет без widgetID.
        let first = try #require(
            model.applyAnalyticsWidgetPick(.report(report.id), for: nil, inDashboard: dashboard.id)
        )
        // Второй лист после закрытия: тот же путь, новый виджет.
        let second = try #require(
            model.applyAnalyticsWidgetPick(.report(report.id), for: nil, inDashboard: dashboard.id)
        )

        #expect(first.id != second.id)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [first.id, second.id])
        #expect(store.analyticsFile.dashboards.first?.widgets.map(\.id) == [first.id, second.id])
    }

    @Test func widgetPickChangesSourceAndKeepsSize() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let chart = try #require(model.createAnalyticsChart(reportID: report.id, kind: .kpi))
        model.saveAnalyticsChart(chart)
        let dashboard = model.createAnalyticsDashboard()
        var widget = try #require(
            model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id)
        )
        widget.span = .full
        widget.height = .large
        model.updateAnalyticsWidget(widget, inDashboard: dashboard.id)

        let picked = try #require(
            model.applyAnalyticsWidgetPick(
                .chart(chart.id),
                for: widget.id,
                inDashboard: dashboard.id
            )
        )

        #expect(picked.id == widget.id)
        #expect(picked.source == .chart(chart.id))
        #expect(picked.span == .full)
        #expect(picked.height == .large)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [widget.id])
        #expect(store.analyticsFile.dashboards.first?.widgets.first?.source == .chart(chart.id))
    }

    @Test func widgetPickRejectsUnknownSourceAndWidget() {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let dashboard = model.createAnalyticsDashboard()
        let saves = store.analyticsSaves

        #expect(model.applyAnalyticsWidgetPick(.report("report-нет"), for: nil, inDashboard: dashboard.id) == nil)
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).isEmpty)
        #expect(
            model.applyAnalyticsWidgetPick(
                .report(report.id),
                for: "widget-нет",
                inDashboard: dashboard.id
            ) == nil
        )
        #expect(model.analyticsWidgets(inDashboard: dashboard.id).isEmpty)
        #expect(store.analyticsSaves == saves)
    }

    // MARK: - Данные и деградация

    @Test func reportWidgetShowsTableAndFollowsReportChanges() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(edited.id), toDashboard: dashboard.id))

        let before = model.analyticsWidgetResult(for: widget)
        #expect(before.status == .ready)
        #expect(before.title == "Задачи")
        #expect(before.table?.totalRows == model.analyticsTable(for: edited).totalRows)
        #expect(before.table?.columns.map(\.field) == ["title", "who"])
        #expect(before.chart == nil)

        edited.filter = .and([
            AnalyticsCondition(field: "who", op: .equals, value: .text("Никого с таким именем")),
        ])
        model.updateAnalyticsReport(edited)

        let after = model.analyticsWidgetResult(for: widget)
        #expect(after.status == .noData)
        #expect(after.status.title == "Нет данных.")
    }

    @Test func deletedReportKeepsWidgetAndDegrades() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))

        model.deleteAnalyticsReport(report.id)

        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [widget.id])
        #expect(store.analyticsFile.dashboards.first?.widgets.map(\.id) == [widget.id])
        let result = model.analyticsWidgetResult(for: widget)
        #expect(result.status == .noReport)
        #expect(result.status.title == "Нет отчёта.")
        #expect(result.table == nil)
    }

    @Test func removedReportColumnsDegradeToNoField() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(edited.id), toDashboard: dashboard.id))

        edited.columns = []
        model.updateAnalyticsReport(edited)

        let result = model.analyticsWidgetResult(for: widget)
        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
    }

    @Test func chartWidgetFollowsChartAndDegrades() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id, kind: .bars))
        var saved = chart
        saved.title = "Нагрузка"
        saved.groupBy = "who"
        model.saveAnalyticsChart(saved)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(
            model.addAnalyticsWidget(.chart(saved.id), toDashboard: dashboard.id)
        )

        let before = model.analyticsWidgetResult(for: widget)
        #expect(before.status == .ready)
        #expect(before.title == "Нагрузка")
        #expect(before.chart?.status == .ready)
        #expect(before.table == nil)

        model.deleteAnalyticsReport(edited.id)

        let after = model.analyticsWidgetResult(for: widget)
        #expect(after.status == .noReport)
        #expect(after.status.title == "Нет отчёта.")
        #expect(after.title == "Нагрузка")
        #expect(after.chart?.status == .noReport)
    }

    @Test func chartWidgetReactsToReportChanges() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id, kind: .bars))
        var saved = chart
        saved.groupBy = "who"
        model.saveAnalyticsChart(saved)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(
            model.addAnalyticsWidget(.chart(saved.id), toDashboard: dashboard.id)
        )

        #expect(model.analyticsWidgetResult(for: widget).status == .ready)

        edited.columns = ["title"]
        model.updateAnalyticsReport(edited)

        let result = model.analyticsWidgetResult(for: widget)
        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
        #expect(result.chart?.status == .noField)
    }

    @Test func deletedChartKeepsWidgetAndDegrades() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let chart = try #require(model.createAnalyticsChart(reportID: report.id))
        model.saveAnalyticsChart(chart)
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(
            model.addAnalyticsWidget(.chart(chart.id), toDashboard: dashboard.id)
        )

        model.deleteAnalyticsChart(chart.id)

        #expect(model.analyticsWidgets(inDashboard: dashboard.id).map(\.id) == [widget.id])
        let result = model.analyticsWidgetResult(for: widget)
        #expect(result.status == .noReport)
        #expect(result.status.title == "Нет отчёта.")
        #expect(result.title == deskLocalized("Диаграмма"))
    }

    @Test func emptyStoreDataGivesNoData() throws {
        let store = TestAvedoStore(AvedoSnapshot.empty)
        let model = AvedoModel(snapshot: .empty, store: store)
        let report = model.createAnalyticsReport()
        let dashboard = model.createAnalyticsDashboard()
        let widget = try #require(model.addAnalyticsWidget(.report(report.id), toDashboard: dashboard.id))

        let result = model.analyticsWidgetResult(for: widget)
        #expect(result.status == .noData)
        #expect(result.status.title == "Нет данных.")
        #expect(result.table?.rows.isEmpty == true)
    }

    @Test func unknownSourceReportWidgetDegradesToNoField() throws {
        let store = TestAvedoStore()
        let unknown = AnalyticsReport(
            id: "report-payments",
            title: "Оплаты",
            source: "payments",
            columns: ["amount"]
        )
        let widget = AnalyticsWidget(id: "widget-1", source: .report("report-payments"))
        let dashboard = AnalyticsDashboard(id: "dashboard-1", title: "Деньги", widgets: [widget])
        store.analyticsFile = AnalyticsFile(
            reports: [unknown],
            selectedDashboard: dashboard.id,
            dashboards: [dashboard]
        )
        let model = model(store: store)

        let result = model.analyticsWidgetResult(for: widget)

        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
        #expect(result.title == "Оплаты")
    }

    @Test func fullWidthWidgetTakesItsOwnRowAndHalvesPairUp() {
        let widgets = [
            AnalyticsWidget(id: "a", source: .report("r1"), span: .half),
            AnalyticsWidget(id: "b", source: .report("r2"), span: .full),
            AnalyticsWidget(id: "c", source: .report("r3"), span: .half),
            AnalyticsWidget(id: "d", source: .report("r4"), span: .half),
            AnalyticsWidget(id: "e", source: .report("r5"), span: .half),
            AnalyticsWidget(id: "f", source: .report("r6"), span: .full),
        ]
        let dashboard = AnalyticsDashboard(id: "d", title: "День", widgets: widgets)

        let rows = dashboard.gridRows

        #expect(rows.map { $0.map(\.id) } == [["a"], ["b"], ["c", "d"], ["e"], ["f"]])
    }
}
