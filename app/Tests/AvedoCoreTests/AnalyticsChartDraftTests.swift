import Foundation
import Testing
@testable import AvedoCore

struct AnalyticsChartDraftTests {
    private var fields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.tasks)
    }

    private func report(columns: [String] = ["who", "column", "comments"]) -> AnalyticsReport {
        AnalyticsReport(
            id: "report-1",
            title: "Задачи",
            source: AnalyticsSourceID.tasks,
            columns: columns
        )
    }

    private func chart(
        groupBy: String? = "who",
        measure: AnalyticsMeasure = .count,
        measureField: String? = nil,
        kind: AnalyticsChartKind = .bars,
        limit: Int? = 8
    ) -> AnalyticsChart {
        AnalyticsChart(
            id: "chart-1",
            title: "Нагрузка",
            report: "report-1",
            kind: kind,
            groupBy: groupBy,
            measure: measure,
            measureField: measureField,
            limit: limit
        )
    }

    @Test func measureOptionsFollowColumnTypes() {
        let columns = (["who", "column", "comments", "closed"]).compactMap { fields[$0] }
        let options = AnalyticsChartMeasureOption.options(columns: columns)

        #expect(options.first?.measure == .count)
        #expect(options.first?.field == nil)
        #expect(options.contains { $0.title == "Сумма · Комментарии" })
        #expect(options.contains { $0.title == "Среднее · Комментарии" })
        #expect(options.contains { $0.title == "Доля · Колонка" })
        #expect(options.contains { $0.title == "Уникальные · Ответственный" })
        #expect(!options.contains { $0.title == "Сумма · Название" })
        var ids = Set<String>()
        #expect(options.allSatisfy { ids.insert($0.id).inserted })
    }

    @Test func normalizeKeepsOnlyReportColumns() {
        var draft = AnalyticsChartDraft(chart: chart(groupBy: "removed"))
        draft.normalize(report: report(), fields: fields)

        #expect(draft.groupBy == "who")
        #expect(draft.measure == .count)
        #expect(draft.measureField == nil)
    }

    @Test func normalizeDropsRemovedValueFieldToCount() {
        var draft = AnalyticsChartDraft(chart: chart(measure: .sum, measureField: "removed"))
        draft.normalize(report: report(columns: ["who"]), fields: fields)

        #expect(draft.measure == .count)
        #expect(draft.measureField == nil)
    }

    @Test func normalizePicksNumericFieldForSum() {
        var draft = AnalyticsChartDraft(chart: chart(measure: .sum, measureField: nil))
        draft.normalize(report: report(columns: ["who", "comments"]), fields: fields)

        #expect(draft.measure == .sum)
        #expect(draft.measureField == "comments")
    }

    @Test func selectingCountClearsValueField() {
        var draft = AnalyticsChartDraft(chart: chart(measure: .sum, measureField: "comments"))
        let options = AnalyticsChartMeasureOption.options(
            columns: ["comments"].compactMap { fields[$0] }
        )
        draft.select(measure: options[0])

        #expect(draft.measure == .count)
        #expect(draft.measureField == nil)
        #expect(draft.measureOptionID == "count|")
    }

    @Test func changingReportRepointsGroupAndLimit() {
        var draft = AnalyticsChartDraft(chart: chart(groupBy: "who", limit: 8))
        let next = AnalyticsReport(
            id: "report-2",
            title: "Компании",
            source: AnalyticsSourceID.companies,
            columns: ["kind", "name"]
        )
        draft.changeReport(
            "report-2",
            report: next,
            fields: AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.companies)
        )

        #expect(draft.report == "report-2")
        #expect(draft.groupBy == "kind")
        #expect(draft.limit == 8)
    }

    @Test func changingKindToBarsPicksGroup() {
        var draft = AnalyticsChartDraft(chart: chart(groupBy: nil, kind: .kpi, limit: nil))
        draft.changeKind(.bars, report: report(), fields: fields)

        #expect(draft.kind == .bars)
        #expect(draft.groupBy == "who")
        #expect(draft.limit == 8)
    }

    @Test func limitIsClamped() {
        var draft = AnalyticsChartDraft(chart: chart(limit: 500))
        draft.normalize(report: report(), fields: fields)
        #expect(draft.limit == 50)

        draft.limit = 0
        draft.normalize(report: report(), fields: fields)
        #expect(draft.limit == 1)
    }

    @Test func savedChartKeepsTrimmedTitleAndExtras() {
        var draft = AnalyticsChartDraft(chart: chart())
        draft.title = "  Нагрузка  "
        draft.extras = ["color": .string("blue")]

        let saved = draft.chart()

        #expect(saved.title == "Нагрузка")
        #expect(saved.extras["color"] == .string("blue"))
        #expect(saved.id == "chart-1")
        #expect(saved.reportID == "report-1")
    }
}
