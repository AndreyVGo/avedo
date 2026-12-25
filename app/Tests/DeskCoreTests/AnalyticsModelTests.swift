import Foundation
import Testing
@testable import DeskCore

struct AnalyticsModelTests {
    private func iso(_ value: String) -> AnalyticsDate {
        AnalyticsDate(iso: value)!
    }

    private func calendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 2
        return calendar
    }

    private func roundTrip<T: Codable & Equatable>(_ value: T) throws -> T {
        let data = try JSONEncoder().encode(value)
        return try JSONDecoder().decode(T.self, from: data)
    }

    @Test func reportRoundTripKeepsNestedFiltersAndSort() throws {
        let report = AnalyticsReport(
            id: "r-1",
            title: "Активные по людям",
            source: AnalyticsSourceID.tasks,
            filter: .and(
                [
                    AnalyticsCondition(field: "column", op: .notEquals, value: .reference(id: "done")),
                    AnalyticsCondition(field: "who", op: .equals, value: .text("Иван")),
                ],
                groups: [
                    .or([
                        AnalyticsCondition(field: "quadrant", op: .equals, value: .reference(id: "1")),
                        AnalyticsCondition(field: "quadrant", op: .equals, value: .reference(id: "2")),
                    ]),
                ]
            ),
            columns: ["id", "title", "column", "quadrant", "who", "closed"],
            sort: [
                AnalyticsSort(field: "quadrant", direction: .ascending),
                AnalyticsSort(field: "title", direction: .descending),
            ]
        )

        let decoded = try roundTrip(report)
        #expect(decoded == report)
        #expect(decoded.filter.groups.first?.combinator == .or)
    }

    @Test func valueRoundTripCoversEveryKind() throws {
        let values: [AnalyticsValue] = [
            .none,
            .text("Текст"),
            .number(12.5),
            .date(iso("2026-12-24")),
            .bool(true),
            .reference(AnalyticsReference(id: "c-1", title: "Компания")),
            .multiReference([
                AnalyticsReference(id: "p-1", title: "Проект"),
                AnalyticsReference(id: "p-2"),
            ]),
        ]
        let decoded = try roundTrip(values)
        #expect(decoded == values)
    }

    @Test func reportDecodeUsesDefaults() throws {
        let json = #"{"id":"r-1","source":"tasks"}"#
        let report = try JSONDecoder().decode(AnalyticsReport.self, from: Data(json.utf8))
        #expect(report.title.isEmpty)
        #expect(report.filter == .all)
        #expect(report.columns.isEmpty)
        #expect(report.sort.isEmpty)
    }

    @Test func filterGroupAndSortDecodeUseDefaults() throws {
        let group = try JSONDecoder().decode(
            AnalyticsFilterGroup.self,
            from: Data(#"{"conditions":[{"field":"title","op":"isEmpty"}]}"#.utf8)
        )
        #expect(group.combinator == .and)
        #expect(group.groups.isEmpty)
        #expect(group.conditions.count == 1)
        #expect(group.conditions.first?.values.isEmpty == true)

        let sort = try JSONDecoder().decode(
            AnalyticsSort.self,
            from: Data(#"{"field":"title"}"#.utf8)
        )
        #expect(sort.direction == .ascending)
    }

    @Test func dateParsingRejectsInvalidDays() {
        #expect(AnalyticsDate(iso: "2026-12-24")?.iso == "2026-12-24")
        #expect(AnalyticsDate(iso: " 2024-02-29 ") != nil)
        #expect(AnalyticsDate(iso: "2026-02-29") == nil)
        #expect(AnalyticsDate(iso: "2026-02-30") == nil)
        #expect(AnalyticsDate(iso: "2026-13-01") == nil)
        #expect(AnalyticsDate(iso: "24.12.2026") == nil)
        #expect(AnalyticsDate(iso: "2026-1-1") == nil)
    }

    @Test func dateComparesAndDisplays() {
        let early = iso("2026-01-15")
        let late = iso("2026-12-24")
        #expect(early < late)
        #expect(early.display == "15.01.2026")
        #expect(late.iso == "2026-12-24")
    }

    @Test func dateBucketsFollowCalendarBoundaries() {
        let cal = calendar()
        let day = AnalyticsDateBucket.make(for: iso("2026-12-24"), granularity: .day, calendar: cal)
        #expect(day.key == "2026-12-24")

        let week = AnalyticsDateBucket.make(for: iso("2026-12-24"), granularity: .week, calendar: cal)
        #expect(week.start == iso("2026-12-21"))
        #expect(week.key == "2026-12-21")

        let yearEdge = AnalyticsDateBucket.make(for: iso("2026-01-01"), granularity: .week, calendar: cal)
        #expect(yearEdge.start == iso("2025-12-29"))

        let month = AnalyticsDateBucket.make(for: iso("2026-12-24"), granularity: .month, calendar: cal)
        #expect(month.start == iso("2026-12-01"))
        #expect(month.key == "2026-12")
        #expect(month.title == "12.2026")

        let quarter = AnalyticsDateBucket.make(for: iso("2026-05-17"), granularity: .quarter, calendar: cal)
        #expect(quarter.start == iso("2026-04-01"))
        #expect(quarter.key == "2026-Q2")

        let year = AnalyticsDateBucket.make(for: iso("2026-12-24"), granularity: .year, calendar: cal)
        #expect(year.start == iso("2026-01-01"))
        #expect(year.key == "2026")
    }

    @Test func emptyValueSemantics() {
        #expect(AnalyticsValue.none.isEmpty)
        #expect(AnalyticsValue.text("   ").isEmpty)
        #expect(AnalyticsValue.reference(AnalyticsReference(id: "  ")).isEmpty)
        #expect(AnalyticsValue.multiReference([]).isEmpty)
        #expect(!AnalyticsValue.number(0).isEmpty)
        #expect(!AnalyticsValue.bool(false).isEmpty)
        #expect(!AnalyticsValue.text("0").isEmpty)
    }

    @Test func valueKeysNormalizeTextAndReferences() {
        #expect(AnalyticsValue.text(" Иван ").identityKey == "иван")
        #expect(
            AnalyticsValue.reference(AnalyticsReference(id: " Company-1 ", title: "Альфа")).identityKey
                == "company-1"
        )
        #expect(
            AnalyticsValue.reference(AnalyticsReference(id: "c-1", title: "Альфа")).matchKeys
                == ["c-1", "альфа"]
        )
        #expect(AnalyticsReference(id: "c-1").display == "c-1")
        #expect(AnalyticsReference(id: "c-1", title: " Альфа ").display == "Альфа")
    }

    @Test func fieldTypesDescribeOperatorsAndMeasures() {
        #expect(AnalyticsFieldType.text.operators.contains(.contains))
        #expect(!AnalyticsFieldType.text.measures.contains(.sum))
        #expect(AnalyticsFieldType.number.measures.contains(.sum))
        #expect(AnalyticsFieldType.number.operators.contains(.between))
        #expect(AnalyticsFieldType.date.operators.contains(.thisQuarter))
        #expect(AnalyticsFieldType.bool.operators == [.isTrue, .isFalse])
        #expect(AnalyticsFieldType.multiReference.operators.contains(.contains))
        #expect(!AnalyticsFieldType.multiReference.operators.contains(.equals))
        #expect(AnalyticsOperator.between.needsTwoValues)
        #expect(!AnalyticsOperator.thisMonth.needsValue)
        #expect(AnalyticsOperator.greaterThan.needsValue)
    }

    @Test func reportContentIgnoresModificationTime() {
        let base = AnalyticsReport(
            id: "r-1",
            title: "Отчёт",
            source: AnalyticsSourceID.tasks,
            columns: ["id"],
            sort: [AnalyticsSort(field: "id")],
            modified: 100
        )
        var later = base
        later.modified = 200
        #expect(base != later)
        #expect(base.sameContent(as: later))

        var renamed = base
        renamed.title = "Другой"
        #expect(!base.sameContent(as: renamed))

        var otherID = base
        otherID.id = "r-2"
        #expect(!base.sameContent(as: otherID))
    }

    @Test func rowValueIsSafeForMissingCell() {
        let row = AnalyticsRow(recordID: "r", cells: [.text("a")])
        #expect(row.value(at: 0) == .text("a"))
        #expect(row.value(at: 3) == .none)
    }
}
