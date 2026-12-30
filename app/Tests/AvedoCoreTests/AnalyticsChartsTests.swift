import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct AnalyticsChartsTests {
    private func report(
        id: String = "report-1",
        title: String = "Активные",
        columns: [String] = ["title", "who", "column"],
        filter: AnalyticsFilterGroup = .all
    ) -> AnalyticsReport {
        AnalyticsReport(
            id: id,
            title: title,
            source: AnalyticsSourceID.tasks,
            filter: filter,
            columns: columns
        )
    }

    private func chart(
        id: String = "chart-1",
        title: String = "Нагрузка",
        reportID: String = "report-1",
        kind: AnalyticsChartKind = .bars,
        groupBy: String? = "who",
        measure: AnalyticsMeasure = .count,
        measureField: String? = nil,
        sort: AnalyticsChartSort = .value,
        limit: Int? = 8,
        extras: [String: AnalyticsJSON] = [:]
    ) -> AnalyticsChart {
        AnalyticsChart(
            id: id,
            title: title,
            report: reportID,
            kind: kind,
            groupBy: groupBy,
            measure: measure,
            measureField: measureField,
            sort: sort,
            limit: limit,
            extras: extras
        )
    }

    private func model(store: TestAvedoStore) -> AvedoModel {
        AvedoModel(snapshot: .sample(), store: store)
    }

    // MARK: - CRUD

    @Test func createChartUsesReportColumnsAndPersists() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport(title: "Задачи")
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let savesBefore = store.analyticsSaves

        let chart = try #require(model.createAnalyticsChart(reportID: edited.id))

        #expect(chart.title == deskLocalized("Новая диаграмма"))
        #expect(chart.report == edited.id)
        #expect(chart.kind == .bars)
        #expect(chart.groupBy == "title")
        #expect(chart.measure == .count)
        #expect(chart.measureField == nil)
        #expect(chart.limit == 8)

        model.saveAnalyticsChart(chart)

        #expect(model.analyticsCharts.map(\.id) == [chart.id])
        #expect(model.analyticsCharts(forReport: edited.id).map(\.id) == [chart.id])
        #expect(store.analyticsSaves == savesBefore + 1)
        #expect(store.analyticsFile.charts.map(\.id) == [chart.id])
    }

    @Test func createChartDoesNotPersistUntilSaved() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()

        let chart = try #require(model.createAnalyticsChart(reportID: report.id))

        #expect(model.analyticsCharts.isEmpty)
        #expect(store.analyticsFile.charts.isEmpty)

        model.saveAnalyticsChart(chart)
        #expect(store.analyticsFile.charts.map(\.id) == [chart.id])
    }

    @Test func createChartForUnknownReportDoesNothing() {
        let store = TestAvedoStore()
        let model = model(store: store)

        #expect(model.createAnalyticsChart(reportID: "report-нет") == nil)
        #expect(model.analyticsCharts.isEmpty)
        #expect(store.analyticsFile.charts.isEmpty)
    }

    @Test func createKPIWithoutGroup() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()

        let chart = try #require(model.createAnalyticsChart(reportID: report.id, kind: .kpi))

        #expect(chart.kind == .kpi)
        #expect(chart.groupBy == nil)
        #expect(chart.limit == nil)
    }

    @Test func updateKeepsExtrasAndPersists() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let created = try #require(model.createAnalyticsChart(reportID: report.id))
        let savesBefore = store.analyticsSaves

        var edited = chart(id: created.id, reportID: report.id, measure: .distinct, measureField: "column")
        edited.title = "Колонки"
        edited.extras = ["color": .string("blue")]
        model.saveAnalyticsChart(edited)

        let saved = try #require(model.analyticsChart(created.id))
        #expect(saved.title == "Колонки")
        #expect(saved.measure == .distinct)
        #expect(saved.measureField == "column")
        #expect(saved.extras["color"] == .string("blue"))
        #expect(store.analyticsSaves == savesBefore + 1)
        #expect(store.analyticsFile.charts.first?.title == "Колонки")
    }

    @Test func deleteRemovesChartAndPersists() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let first = try #require(model.createAnalyticsChart(reportID: report.id))
        let second = try #require(model.createAnalyticsChart(reportID: report.id, kind: .kpi))
        model.saveAnalyticsChart(first)
        model.saveAnalyticsChart(second)

        model.deleteAnalyticsChart(first.id)
        #expect(model.analyticsCharts.map(\.id) == [second.id])
        #expect(store.analyticsFile.charts.map(\.id) == [second.id])

        model.deleteAnalyticsChart("chart-нет")
        #expect(model.analyticsCharts.map(\.id) == [second.id])
    }

    @Test func chartsSurviveRestart() throws {
        let store = TestAvedoStore()
        let first = model(store: store)
        let report = first.createAnalyticsReport(title: "После перезапуска")
        let chart = try #require(first.createAnalyticsChart(reportID: report.id, kind: .pie))
        var edited = chart
        edited.title = "Доли"
        edited.sort = .label
        edited.limit = 5
        first.saveAnalyticsChart(edited)

        let second = model(store: store)

        let restored = try #require(second.analyticsChart(chart.id))
        #expect(restored.title == "Доли")
        #expect(restored.kind == .pie)
        #expect(restored.sort == .label)
        #expect(restored.limit == 5)
        #expect(restored.report == report.id)
        #expect(second.analyticsCharts(forReport: report.id).count == 1)
    }

    @Test func chartChangesStayOutOfTaskUndoAndSnapshot() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let cards = model.cards
        let baseline = store.fullSaves
        let baselineSnapshot = store.snapshot

        let chart = try #require(model.createAnalyticsChart(reportID: report.id))
        var edited = chart
        edited.title = "Другая"
        model.saveAnalyticsChart(edited)
        model.deleteAnalyticsChart(chart.id)

        #expect(model.canUndo == false)
        #expect(model.cards == cards)
        #expect(store.fullSaves == baseline)
        #expect(store.snapshot == baselineSnapshot)
    }

    // MARK: - Данные диаграммы

    @Test func chartDataFollowsReportColumnsAndFacts() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.columns = ["title", "who", "column"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id, kind: .bars))
        var bars = chart
        bars.groupBy = "who"
        model.saveAnalyticsChart(bars)

        let result = model.analyticsChartResult(for: bars)

        #expect(result.status == .ready)
        #expect(result.groupTitle == "Ответственный")
        #expect(!result.points.isEmpty)
        #expect(result.points.reduce(0) { $0 + $1.count } <= result.totalRows)
        #expect(result.totalRows == model.analyticsTable(for: edited).totalRows)
    }

    @Test func chartUpdatesWhenReportChanges() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id, kind: .kpi))
        let before = model.analyticsChartResult(for: chart)
        #expect(before.status == .ready)

        edited.filter = .and([
            AnalyticsCondition(field: "who", op: .equals, value: .text("Никого с таким именем")),
        ])
        model.updateAnalyticsReport(edited)

        let after = model.analyticsChartResult(for: chart)
        #expect(after.status == .noData)
        #expect(after.status.title == "Нет данных.")
    }

    @Test func removedReportColumnDegradesToNoField() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.columns = ["title", "who"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id))
        var bars = chart
        bars.groupBy = "who"
        model.saveAnalyticsChart(bars)

        edited.columns = ["title"]
        model.updateAnalyticsReport(edited)

        let result = model.analyticsChartResult(for: bars)
        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
    }

    @Test func deletedReportKeepsChartAndDegrades() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        let chart = try #require(model.createAnalyticsChart(reportID: report.id))
        model.saveAnalyticsChart(chart)

        model.deleteAnalyticsReport(report.id)

        #expect(model.analyticsCharts.map(\.id) == [chart.id])
        #expect(store.analyticsFile.charts.map(\.id) == [chart.id])
        let result = model.analyticsChartResult(for: chart)
        #expect(result.status == .noReport)
        #expect(result.status.title == "Нет отчёта.")
    }

    @Test func chartOnEmptyStoreDataDegrades() throws {
        let store = TestAvedoStore(AvedoSnapshot.empty)
        let model = AvedoModel(snapshot: .empty, store: store)
        let report = model.createAnalyticsReport()
        let chart = try #require(model.createAnalyticsChart(reportID: report.id))

        let result = model.analyticsChartResult(for: chart)
        #expect(result.status == .noData)
        #expect(result.points.isEmpty)
    }

    @Test func unknownSourceChartDoesNotCrash() throws {
        let store = TestAvedoStore()
        let unknown = report(id: "report-payments", title: "Оплаты", columns: ["amount"])
        store.analyticsFile = AnalyticsFile(reports: [unknown], charts: [
            chart(reportID: "report-payments", groupBy: "amount"),
        ])
        let model = model(store: store)

        let chart = try #require(model.analyticsChart("chart-1"))
        let result = model.analyticsChartResult(for: chart)

        #expect(result.status != .ready)
        #expect(result.title == "Нагрузка")
    }

    @Test func chartWithMissingValueFieldDegrades() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.columns = ["title", "comments"]
        model.updateAnalyticsReport(edited)
        let chart = try #require(model.createAnalyticsChart(reportID: edited.id))
        var sum = chart
        sum.groupBy = "title"
        sum.measure = .sum
        sum.measureField = "removed"
        model.saveAnalyticsChart(sum)

        let result = model.analyticsChartResult(for: sum)
        #expect(result.status == .noField)
    }

    @Test func firstChartChangeReplacesRawChartsPlaceholder() throws {
        let store = TestAvedoStore()
        let report = report()
        store.analyticsFile = AnalyticsFile(
            reports: [report],
            extras: ["charts": .array([.object(["title": .string("Без id")])])]
        )
        let model = model(store: store)

        let chart = try #require(model.createAnalyticsChart(reportID: report.id))
        model.saveAnalyticsChart(chart)

        #expect(store.analyticsFile.charts.map(\.id) == [chart.id])
        #expect(store.analyticsFile.extras["charts"] == nil)
    }

    @Test func chartsAreGroupedByReport() throws {
        let store = TestAvedoStore()
        let model = model(store: store)
        let first = model.createAnalyticsReport(title: "Первый")
        let second = model.createAnalyticsReport(title: "Второй")
        let a = try #require(model.createAnalyticsChart(reportID: first.id))
        let b = try #require(model.createAnalyticsChart(reportID: second.id))
        let c = try #require(model.createAnalyticsChart(reportID: first.id, kind: .table))
        model.saveAnalyticsChart(a)
        model.saveAnalyticsChart(b)
        model.saveAnalyticsChart(c)

        #expect(model.analyticsCharts(forReport: first.id).map(\.id) == [a.id, c.id])
        #expect(model.analyticsCharts(forReport: second.id).map(\.id) == [b.id])
        #expect(model.analyticsCharts(forReport: "report-нет").isEmpty)
    }
}
