import Foundation
import Testing
@testable import AvedoCore

struct AnalyticsChartEngineTests {
    // MARK: - Фикстуры

    private var fields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.tasks)
    }

    private func date(_ iso: String) -> AnalyticsDate {
        AnalyticsDate(iso: iso)!
    }

    private func records() -> [AnalyticsRecord] {
        [
            AnalyticsRecord(id: "T-1", values: [
                "id": .text("T-1"),
                "title": .text("Alpha"),
                "column": .reference(id: "work", title: "В работе"),
                "who": .text("Иван"),
                "comments": .number(3),
                "closed": .date(date("2026-12-20")),
            ]),
            AnalyticsRecord(id: "T-2", values: [
                "id": .text("T-2"),
                "title": .text("Beta"),
                "column": .reference(id: "new", title: "Новые"),
                "who": .text("иван"),
                "comments": .number(1),
            ]),
            AnalyticsRecord(id: "T-3", values: [
                "id": .text("T-3"),
                "title": .text("Gamma"),
                "column": .reference(id: "work", title: "В работе"),
                "who": .text("Пётр"),
                "comments": .number(0),
            ]),
            AnalyticsRecord(id: "T-4", values: [
                "id": .text("T-4"),
                "title": .text("Delta"),
                "column": .reference(id: "done", title: "Закрыты"),
                "who": .text("Анна"),
                "comments": .number(10),
            ]),
            AnalyticsRecord(id: "T-5", values: [
                "id": .text("T-5"),
                "title": .text("Epsilon"),
                "column": .reference(id: "new", title: "Новые"),
                "comments": .number(2),
            ]),
        ]
    }

    private func report(
        columns: [String] = ["title", "who", "column", "comments"],
        filter: AnalyticsFilterGroup = .all
    ) -> AnalyticsReport {
        AnalyticsReport(
            id: "report-1",
            title: "Задачи",
            source: AnalyticsSourceID.tasks,
            filter: filter,
            columns: columns
        )
    }

    private func chart(
        kind: AnalyticsChartKind = .bars,
        groupBy: String? = "who",
        measure: AnalyticsMeasure = .count,
        measureField: String? = nil,
        sort: AnalyticsChartSort = .value,
        limit: Int? = nil
    ) -> AnalyticsChart {
        AnalyticsChart(
            id: "chart-1",
            title: "Нагрузка",
            report: "report-1",
            kind: kind,
            groupBy: groupBy,
            measure: measure,
            measureField: measureField,
            sort: sort,
            limit: limit
        )
    }

    private func evaluate(
        _ chart: AnalyticsChart,
        report: AnalyticsReport? = nil,
        records: [AnalyticsRecord]? = nil
    ) -> AnalyticsChartResult {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return AnalyticsEngine.chart(
            chart,
            report: report ?? self.report(),
            records: records ?? self.records(),
            fields: fields,
            calendar: calendar
        )
    }

    // MARK: - Группировка и агрегации

    @Test func countGroupsByReportColumn() {
        let result = evaluate(chart())

        #expect(result.status == .ready)
        #expect(result.points.map(\.label) == ["Иван", "Анна", "Пётр", "—"])
        #expect(result.points.map(\.count) == [2, 1, 1, 1])
        #expect(result.points.map(\.text) == ["2", "1", "1", "1"])
        #expect(result.totalText == "5")
        #expect(result.groupTitle == "Ответственный")
        #expect(result.measureTitle == "Количество")
    }

    @Test func topLimitFoldsRestIntoOther() {
        let result = evaluate(chart(limit: 2))

        // Топ-2 по значению плюс сводная группа: всего три точки.
        #expect(result.points.map(\.label) == ["Иван", "Анна", "Другое"])
        #expect(result.points.map(\.count) == [2, 1, 2])
        #expect(result.points.last?.key == "other")
        #expect(result.totalRows == 5)
    }

    @Test func labelSortKeepsOtherLast() {
        let result = evaluate(chart(sort: .label, limit: 3))

        #expect(result.points.map(\.label) == ["Анна", "Иван", "Пётр", "Другое"])
        #expect(result.points.last?.key == "other")
    }

    @Test func sumAverageMinAndMaxTakeValueField() {
        let sum = evaluate(chart(measure: .sum, measureField: "comments"))
        #expect(sum.points.map(\.label) == ["Анна", "Иван", "—", "Пётр"])
        #expect(sum.points.map(\.text) == ["10", "4", "2", "0"])
        #expect(sum.measureTitle == "Сумма · Комментарии")
        #expect(sum.totalText == "16")

        let average = evaluate(chart(measure: .average, measureField: "comments"))
        #expect(average.points.first { $0.label == "Иван" }?.text == "2")
        #expect(average.points.first { $0.label == "Пётр" }?.text == "0")

        let min = evaluate(chart(measure: .min, measureField: "comments"))
        #expect(min.points.first { $0.label == "Иван" }?.text == "1")

        let max = evaluate(chart(measure: .max, measureField: "comments"))
        #expect(max.points.first { $0.label == "Иван" }?.text == "3")
    }

    @Test func distinctCountsUniqueValuesPerGroup() {
        let result = evaluate(chart(measure: .distinct, measureField: "column"))

        #expect(result.points.first { $0.label == "Иван" }?.text == "2")
        #expect(result.points.first { $0.label == "Анна" }?.text == "1")
        #expect(result.measureTitle == "Уникальные · Колонка")
    }

    @Test func shareIsShownInPercent() {
        let result = evaluate(chart(groupBy: "column", measure: .share))

        #expect(result.points.first { $0.label == "В работе" }?.text == "40%")
        #expect(result.points.first { $0.label == "Новые" }?.text == "40%")
        #expect(result.measureTitle == "Доля")
    }

    @Test func averageOfOtherIsWeightedByCount() {
        let result = evaluate(chart(measure: .average, measureField: "comments", limit: 2))

        // Голова: Анна (10, 1 запись) и Иван (2, 2 записи); «Другое»: Пётр 0 и пусто 2.
        let other = result.points.first { $0.key == "other" }
        #expect(other?.count == 2)
        #expect(other?.text == "1")
    }

    // MARK: - Группировка только по колонкам отчёта

    @Test func groupByMustBeReportColumn() {
        let result = evaluate(chart(), report: report(columns: ["title", "comments"]))

        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
        #expect(result.points.isEmpty)
    }

    @Test func removedGroupFieldDegradesToNoField() {
        let result = evaluate(chart(groupBy: "removed"))

        #expect(result.status == .noField)
        #expect(result.status.title == "Нет поля.")
    }

    @Test func removedMeasureFieldDegradesToNoField() {
        let result = evaluate(chart(measure: .sum, measureField: "removed"))

        #expect(result.status == .noField)
    }

    @Test func nonNumericMeasureFieldDegradesToNoField() {
        let result = evaluate(chart(measure: .sum, measureField: "who"))

        #expect(result.status == .noField)
    }

    @Test func barredChartWithoutGroupDegradesToNoField() {
        let result = evaluate(chart(groupBy: nil))

        #expect(result.status == .noField)
    }

    @Test func unknownReportFieldStillRendersKnownColumns() {
        let result = evaluate(chart(), report: report(columns: ["title", "who", "removed"]))

        #expect(result.status == .ready)
        #expect(result.issues.contains(.unknownField("removed")))
        #expect(result.points.count == 4)
    }

    // MARK: - KPI и таблица

    @Test func kpiCountsWholeSelectionWithoutGroups() {
        let result = evaluate(chart(kind: .kpi))

        #expect(result.status == .ready)
        #expect(result.points.isEmpty)
        #expect(result.totalText == "5")
        #expect(result.measureTitle == "Количество")
    }

    @Test func kpiSumUsesValueField() {
        let result = evaluate(chart(kind: .kpi, groupBy: "who", measure: .sum, measureField: "comments"))

        #expect(result.totalText == "16")
        #expect(result.points.isEmpty)
    }

    @Test func tableWithoutGroupShowsSingleValue() {
        let result = evaluate(chart(kind: .table, groupBy: nil, measure: .count))

        #expect(result.status == .ready)
        #expect(result.points.isEmpty)
        #expect(result.totalText == "5")
    }

    @Test func tableWithGroupKeepsAllGroups() {
        let result = evaluate(chart(kind: .table, limit: nil))

        #expect(result.points.count == 4)
    }

    @Test func lineGroupsDatesByDay() {
        let result = evaluate(
            chart(kind: .line, groupBy: "closed"),
            report: report(columns: ["title", "closed"])
        )

        #expect(result.status == .ready)
        #expect(result.points.map(\.label) == ["—", "20.12.2026"])
        #expect(result.points.map(\.count) == [4, 1])
    }

    // MARK: - Пустые состояния

    @Test func missingReportDegradesToNoReport() {
        let result = AnalyticsEngine.chart(
            chart(),
            report: nil,
            records: records(),
            fields: fields
        )

        #expect(result.status == .noReport)
        #expect(result.status.title == "Нет отчёта.")
    }

    @Test func emptySelectionDegradesToNoData() {
        let empty = report(filter: .and([
            AnalyticsCondition(field: "who", op: .equals, value: .text("Никого")),
        ]))
        let result = evaluate(chart(), report: empty)

        #expect(result.status == .noData)
        #expect(result.status.title == "Нет данных.")
        #expect(result.points.isEmpty)
        #expect(result.totalRows == 0)
    }

    @Test func emptyRecordsGiveNoData() {
        let result = evaluate(chart(), records: [])

        #expect(result.status == .noData)
    }

    @Test func filterNarrowsChartData() {
        let narrowed = report(filter: .and([
            AnalyticsCondition(field: "column", op: .equals, value: .reference(id: "work", title: "В работе")),
        ]))

        let result = evaluate(chart(), report: narrowed)

        #expect(result.status == .ready)
        #expect(result.totalText == "2")
        #expect(result.points.map(\.label) == ["Иван", "Пётр"])
    }

    @Test func everyKindRendersOrDegradesHonestly() {
        for kind in AnalyticsChartKind.allCases where kind != .table {
            let result = evaluate(chart(kind: kind, groupBy: kind.needsGroupBy ? "column" : nil))
            #expect(result.status == .ready)
            if kind == .kpi {
                #expect(result.points.isEmpty)
                #expect(result.totalText == "5")
            } else {
                #expect(!result.points.isEmpty)
            }
        }

        let grouped = evaluate(chart(kind: .table, groupBy: "column"))
        #expect(grouped.status == .ready)
        #expect(!grouped.points.isEmpty)

        let flat = evaluate(chart(kind: .table, groupBy: nil))
        #expect(flat.points.isEmpty)
        #expect(flat.totalText == "5")
    }

    // MARK: - Подписи

    @Test func chartTitlesAreNonEmptyAndLimitsAreStable() {
        #expect(AnalyticsChartKind.allCases.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        #expect(AnalyticsChartSort.allCases.allSatisfy {
            !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        })
        #expect(AnalyticsChartKind.kpi.defaultLimit == nil)
        #expect(AnalyticsChartKind.bars.defaultLimit == 8)
    }
}
