import Foundation
import Testing
@testable import AvedoCore

struct AnalyticsEngineTests {
    // MARK: - Фикстуры

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.firstWeekday = 2
        return calendar
    }

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 12))!
    }

    private func date(_ iso: String) -> AnalyticsDate {
        AnalyticsDate(iso: iso)!
    }

    private var fields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.tasks)
    }

    private var year: AnalyticsDate {
        date("2026-12-24")
    }

    private func tasks() -> [AnalyticsRecord] {
        [
            AnalyticsRecord(id: "T-1", values: [
                "id": .text("T-1"),
                "title": .text("Alpha"),
                "column": .reference(id: "work", title: "В работе"),
                "quadrant": .reference(id: "1", title: "1"),
                "who": .text(" Иван "),
                "comments": .number(3),
                "closed": .date(date("2026-12-20")),
                "branches": .multiReference([
                    AnalyticsReference(id: "customer:Мир", title: "Заказчик: Мир"),
                    AnalyticsReference(id: "project:Один", title: "Проект: Один"),
                ]),
            ]),
            AnalyticsRecord(id: "T-2", values: [
                "id": .text("T-2"),
                "title": .text("beta"),
                "column": .reference(id: "new", title: "Новые"),
                "quadrant": .reference(id: "2", title: "2"),
                "who": .text("иван"),
                "comments": .number(1),
                "closed": .date(date("2026-11-30")),
            ]),
            AnalyticsRecord(id: "T-3", values: [
                "id": .text("T-3"),
                "title": .text("Gamma"),
                "column": .reference(id: "done", title: "Закрыты"),
                "quadrant": .reference(id: "2", title: "2"),
                "who": .text("Пётр"),
                "comments": .number(0),
                "closed": .date(date("2026-01-15")),
            ]),
            AnalyticsRecord(id: "T-4", values: [
                "id": .text("T-4"),
                "title": .text("Delta"),
                "column": .reference(id: "wait", title: "Ожидание ответа"),
                "quadrant": .reference(id: "3", title: "3"),
                "branches": .multiReference([
                    AnalyticsReference(id: "customer:Мир", title: "Заказчик: Мир"),
                ]),
            ]),
        ]
    }

    private var boolFields: [String: AnalyticsFieldDescriptor] {
        ["flag": AnalyticsFieldDescriptor(id: "flag", title: "Флаг", type: .bool)]
    }

    private func booleanRecords() -> [AnalyticsRecord] {
        [
            AnalyticsRecord(id: "B-1", values: ["flag": .bool(true)]),
            AnalyticsRecord(id: "B-2", values: ["flag": .bool(false)]),
            AnalyticsRecord(id: "B-3"),
        ]
    }

    private func datedRecords() -> [AnalyticsRecord] {
        [
            AnalyticsRecord(id: "D-1", values: ["d": .date(date("2026-12-21"))]),
            AnalyticsRecord(id: "D-2", values: ["d": .date(date("2026-12-23"))]),
            AnalyticsRecord(id: "D-3", values: ["d": .date(date("2026-12-20"))]),
            AnalyticsRecord(id: "D-4", values: ["d": .date(date("2026-11-30"))]),
            AnalyticsRecord(id: "D-5", values: ["d": .date(date("2026-01-15"))]),
            AnalyticsRecord(id: "D-6", values: ["d": .date(date("2025-12-31"))]),
            AnalyticsRecord(id: "D-7"),
        ]
    }

    private var dateFields: [String: AnalyticsFieldDescriptor] {
        ["d": AnalyticsFieldDescriptor(id: "d", title: "Дата", type: .date)]
    }

    private func filtered(_ group: AnalyticsFilterGroup) -> [String] {
        AnalyticsEngine.filter(tasks(), by: group, fields: fields, calendar: calendar, now: now).map(\.id)
    }

    private func labels(_ groups: [AnalyticsGroupResult]) -> [String] {
        groups.map(\.label)
    }

    private func counts(_ groups: [AnalyticsGroupResult]) -> [Int] {
        groups.map(\.count)
    }

    // MARK: - Фильтры: текст и ссылки

    @Test func textOperatorsIgnoreCaseAndSpaces() {
        #expect(filtered(.and([
            AnalyticsCondition(field: "who", op: .equals, value: .text("иван")),
        ])) == ["T-1", "T-2"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "who", op: .notEquals, value: .text("ИВАН")),
        ])) == ["T-3", "T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "title", op: .contains, value: .text("ALP")),
        ])) == ["T-1"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "title", op: .notContains, value: .text("alp")),
        ])) == ["T-2", "T-3", "T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "who", op: .isEmpty),
        ])) == ["T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "who", op: .isNotEmpty),
        ])) == ["T-1", "T-2", "T-3"])
    }

    @Test func choiceOperatorsMatchByIDAndTitle() {
        #expect(filtered(.and([
            AnalyticsCondition(field: "column", op: .equals, value: .reference(id: "work")),
        ])) == ["T-1"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "column", op: .equals, value: .text("Новые")),
        ])) == ["T-2"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "column", op: .inList, values: [
                .reference(id: "new"),
                .reference(id: "wait"),
            ]),
        ])) == ["T-2", "T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "column", op: .notInList, values: [
                .reference(id: "new"),
                .reference(id: "wait"),
            ]),
        ])) == ["T-1", "T-3"])
    }

    @Test func multiReferenceContainsAndEmptiness() {
        #expect(filtered(.and([
            AnalyticsCondition(field: "branches", op: .contains, value: .reference(id: "customer:Мир")),
        ])) == ["T-1", "T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "branches", op: .contains, value: .text("Заказчик: Мир")),
        ])) == ["T-1", "T-4"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "branches", op: .notContains, value: .reference(id: "customer:Мир")),
        ])) == ["T-2", "T-3"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "branches", op: .isEmpty),
        ])) == ["T-2", "T-3"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "branches", op: .isNotEmpty),
        ])) == ["T-1", "T-4"])
    }

    @Test func referenceFieldsMatchIDOrDisplayName() {
        let peopleFields = ["company": AnalyticsFieldDescriptor(id: "company", title: "Компания", type: .reference)]
        let records = [
            AnalyticsRecord(id: "P-1", values: [
                "company": .reference(id: "c-1", title: "Альфа"),
            ]),
            AnalyticsRecord(id: "P-2", values: [
                "company": .reference(id: "c-2", title: "Бета"),
            ]),
            AnalyticsRecord(id: "P-3"),
        ]
        let byID = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "company", op: .equals, value: .reference(id: "c-1"))]),
            fields: peopleFields
        ).map(\.id)
        let byName = AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "company", op: .equals, value: .text("альфа"))]),
            fields: peopleFields
        ).map(\.id)
        #expect(byID == ["P-1"])
        #expect(byName == ["P-1"])
        #expect(AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "company", op: .isEmpty)]),
            fields: peopleFields
        ).map(\.id) == ["P-3"])
    }

    // MARK: - Фильтры: числа и логика

    @Test func numberOperatorsCompareAndIncludeBoundaries() {
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .greaterThan, value: .number(1)),
        ])) == ["T-1"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .greaterOrEqual, value: .number(1)),
        ])) == ["T-1", "T-2"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .lessThan, value: .number(1)),
        ])) == ["T-3"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .lessOrEqual, value: .number(1)),
        ])) == ["T-2", "T-3"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .between, values: [.number(1), .number(3)]),
        ])) == ["T-1", "T-2"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .between, values: [.number(5), .number(1)]),
        ])) == ["T-1", "T-2"])
        #expect(filtered(.and([
            AnalyticsCondition(field: "comments", op: .isEmpty),
        ])) == ["T-4"])
    }

    @Test func andOrNestingRespectsGroups() {
        let group = AnalyticsFilterGroup.and(
            [AnalyticsCondition(field: "column", op: .notEquals, value: .reference(id: "done"))],
            groups: [
                .or([
                    AnalyticsCondition(field: "quadrant", op: .equals, value: .reference(id: "1")),
                    AnalyticsCondition(field: "quadrant", op: .equals, value: .reference(id: "2")),
                ]),
            ]
        )
        #expect(filtered(group) == ["T-1", "T-2"])

        let nested = AnalyticsFilterGroup.or(
            [],
            groups: [
                .and([
                    AnalyticsCondition(field: "column", op: .equals, value: .reference(id: "done")),
                ]),
                .and([
                    AnalyticsCondition(field: "who", op: .equals, value: .text("пётр")),
                ]),
            ]
        )
        #expect(filtered(nested) == ["T-3"])
    }

    @Test func emptyFilterMatchesEverything() {
        #expect(filtered(.all) == ["T-1", "T-2", "T-3", "T-4"])
        #expect(filtered(.and()) == ["T-1", "T-2", "T-3", "T-4"])
        #expect(filtered(.or(groups: [.or()])) == ["T-1", "T-2", "T-3", "T-4"])
    }

    @Test func unknownFieldDoesNotThrowAndCanStillMatchOtherBranch() {
        let onlyUnknown = filtered(.and([
            AnalyticsCondition(field: "nope", op: .equals, value: .text("x")),
        ]))
        #expect(onlyUnknown.isEmpty)

        let withOtherBranch = filtered(.or([
            AnalyticsCondition(field: "nope", op: .equals, value: .text("x")),
            AnalyticsCondition(field: "column", op: .equals, value: .reference(id: "work")),
        ]))
        #expect(withOtherBranch == ["T-1"])

        let wrongOperator = AnalyticsEngine.filter(
            tasks(),
            by: .and([AnalyticsCondition(field: "closed", op: .equals, value: .date(date("2026-12-20")))]),
            fields: fields
        )
        #expect(wrongOperator.isEmpty)
    }

    // MARK: - Фильтры: даты

    @Test func dateBoundariesAreInclusive() {
        func ids(_ group: AnalyticsFilterGroup) -> [String] {
            AnalyticsEngine.filter(datedRecords(), by: group, fields: dateFields, calendar: calendar, now: now)
                .map(\.id)
        }

        #expect(ids(.and([
            AnalyticsCondition(field: "d", op: .between, values: [
                .date(date("2026-01-15")),
                .date(date("2026-12-20")),
            ]),
        ])) == ["D-3", "D-4", "D-5"])
        #expect(ids(.and([
            AnalyticsCondition(field: "d", op: .onDay, value: .date(date("2026-12-21"))),
        ])) == ["D-1"])
        #expect(ids(.and([
            AnalyticsCondition(field: "d", op: .before, value: .date(date("2026-01-16"))),
        ])) == ["D-5", "D-6"])
        #expect(ids(.and([
            AnalyticsCondition(field: "d", op: .after, value: .date(date("2026-12-20"))),
        ])) == ["D-1", "D-2"])
        #expect(ids(.and([
            AnalyticsCondition(field: "d", op: .isEmpty),
        ])) == ["D-7"])
    }

    @Test func thisPeriodOperatorsFollowCalendar() {
        func ids(_ op: AnalyticsOperator) -> [String] {
            AnalyticsEngine.filter(
                datedRecords(),
                by: .and([AnalyticsCondition(field: "d", op: op)]),
                fields: dateFields,
                calendar: calendar,
                now: now
            ).map(\.id)
        }

        #expect(ids(.thisDay) == [])
        #expect(ids(.thisWeek) == ["D-1", "D-2"])
        #expect(ids(.thisMonth) == ["D-1", "D-2", "D-3"])
        #expect(ids(.thisQuarter) == ["D-1", "D-2", "D-3", "D-4"])
        #expect(ids(.thisYear) == ["D-1", "D-2", "D-3", "D-4", "D-5"])
    }

    @Test func moneyBehavesLikeNumberWithMoneyFormat() {
        let moneyFields = [
            "amount": AnalyticsFieldDescriptor(id: "amount", title: "Сумма", type: .money, format: .money),
        ]
        let records = [
            AnalyticsRecord(id: "M-1", values: ["amount": .number(100.5)]),
            AnalyticsRecord(id: "M-2"),
            AnalyticsRecord(id: "M-3", values: ["amount": .number(0)]),
        ]
        #expect(moneyFields["amount"]?.format == .money)
        #expect(moneyFields["amount"]?.measures.contains(.sum) == true)
        #expect(AnalyticsEngine.filter(
            records,
            by: .and([AnalyticsCondition(field: "amount", op: .greaterThan, value: .number(0))]),
            fields: moneyFields
        ).map(\.id) == ["M-1"])
        #expect(AnalyticsEngine.aggregate(records, measure: .sum, field: "amount", fields: moneyFields) == .number(100.5))
        let groups = AnalyticsEngine.group(records, by: "amount", fields: moneyFields)
        #expect(labels(groups) == ["100.5", "—", "0"])
        #expect(counts(groups) == [1, 1, 1])
        #expect(AnalyticsEngine.sortedRecords(
            records,
            by: [AnalyticsSort(field: "amount")],
            fields: moneyFields
        ).map(\.id) == ["M-3", "M-1", "M-2"])
    }

    @Test func boolOperatorsAndGrouping() {
        func ids(_ condition: AnalyticsCondition) -> [String] {
            AnalyticsEngine.filter(
                booleanRecords(),
                by: .and([condition]),
                fields: boolFields
            ).map(\.id)
        }

        #expect(ids(AnalyticsCondition(field: "flag", op: .isTrue)) == ["B-1"])
        #expect(ids(AnalyticsCondition(field: "flag", op: .isFalse)) == ["B-2"])

        let groups = AnalyticsEngine.group(booleanRecords(), by: "flag", fields: boolFields)
        #expect(labels(groups) == [deskLocalized("Да"), deskLocalized("Нет"), "—"])
        #expect(counts(groups) == [1, 1, 1])
    }

    // MARK: - Группировка

    @Test func textGroupingNormalizesKeysAndKeepsFirstLabel() {
        let groups = AnalyticsEngine.group(tasks(), by: "who", fields: fields)
        #expect(labels(groups) == ["Иван", "Пётр", "—"])
        #expect(counts(groups) == [2, 1, 1])
        #expect(groups.map(\.share) == [0.5, 0.25, 0.25])
        #expect(groups[0].value == .text("Иван"))
        #expect(groups[2].value == .none)
    }

    @Test func choiceGroupingUsesOptionTitles() {
        let groups = AnalyticsEngine.group(tasks(), by: "column", fields: fields)
        #expect(labels(groups) == ["В работе", "Новые", "Закрыты", "Ожидание ответа"])
        #expect(counts(groups) == [1, 1, 1, 1])
        #expect(groups[0].value == .reference(AnalyticsReference(id: "work", title: "В работе")))
    }

    @Test func dateGroupingUsesGranularity() {
        let months = AnalyticsEngine.group(tasks(), by: "closed", fields: fields, granularity: .month, calendar: calendar)
        #expect(labels(months) == ["12.2026", "11.2026", "01.2026", "—"])
        #expect(counts(months) == [1, 1, 1, 1])
        #expect(months[0].value == .date(date("2026-12-01")))

        let quarters = AnalyticsEngine.group(tasks(), by: "closed", fields: fields, granularity: .quarter, calendar: calendar)
        #expect(labels(quarters) == ["2026-Q4", "2026-Q1", "—"])

        let years = AnalyticsEngine.group(tasks(), by: "closed", fields: fields, granularity: .year, calendar: calendar)
        #expect(labels(years) == ["2026", "—"])
    }

    @Test func multiReferenceGroupingSplitsRecords() {
        let groups = AnalyticsEngine.group(tasks(), by: "branches", fields: fields)
        #expect(labels(groups) == ["Заказчик: Мир", "Проект: Один", "—"])
        #expect(counts(groups) == [2, 1, 2])
        let shareSum = groups.reduce(0) { $0 + $1.share }
        #expect(shareSum > 1)
    }

    @Test func numberGroupingUsesStableKeys() {
        let groups = AnalyticsEngine.group(tasks(), by: "comments", fields: fields)
        #expect(labels(groups) == ["3", "1", "0", "—"])
        #expect(counts(groups) == [1, 1, 1, 1])
    }

    @Test func groupingUnknownFieldReturnsEmpty() {
        #expect(AnalyticsEngine.group(tasks(), by: "nope", fields: fields).isEmpty)
    }

    // MARK: - Агрегации

    @Test func ungroupedAggregations() {
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .count, field: nil, fields: fields) == .number(4))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .distinct, field: "who", fields: fields) == .number(2))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .sum, field: "comments", fields: fields) == .number(4))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .average, field: "comments", fields: fields) == .number(4.0 / 3.0))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .min, field: "comments", fields: fields) == .number(0))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .max, field: "comments", fields: fields) == .number(3))
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .sum, field: "closed", fields: fields) == .none)
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .distinct, field: "nope", fields: fields) == .none)
        #expect(AnalyticsEngine.aggregate(tasks(), measure: .share, field: "who", fields: fields) == .none)
    }

    @Test func groupedAggregationsAndShare() {
        let sums = AnalyticsEngine.group(tasks(), by: "column", fields: fields, measure: .sum, measureField: "comments")
        #expect(sums.map(\.measure) == [.number(3), .number(1), .number(0), .none])
        #expect(sums.map(\.measureKind) == [.sum, .sum, .sum, .sum])

        let averages = AnalyticsEngine.group(tasks(), by: "who", fields: fields, measure: .average, measureField: "comments")
        #expect(averages.map(\.measure) == [.number(2), .number(0), .none])

        let shares = AnalyticsEngine.group(tasks(), by: "who", fields: fields, measure: .share)
        #expect(shares.map(\.measure) == [.number(0.5), .number(0.25), .number(0.25)])
        #expect(shares.map(\.share) == [0.5, 0.25, 0.25])

        let distinct = AnalyticsEngine.group(tasks(), by: "column", fields: fields, measure: .distinct, measureField: "who")
        #expect(distinct.map(\.measure) == [.number(1), .number(1), .number(1), .number(0)])
    }

    @Test func aggregatesHandleEmptyData() {
        #expect(AnalyticsEngine.aggregate([], measure: .count, field: nil, fields: fields) == .number(0))
        #expect(AnalyticsEngine.aggregate([], measure: .sum, field: "comments", fields: fields) == .none)
        #expect(AnalyticsEngine.group([], by: "who", fields: fields).isEmpty)
        #expect(AnalyticsEngine.group([], by: "nope", fields: fields).isEmpty)
    }

    // MARK: - Сортировка

    @Test func rowsSortNumbersAndPushEmptyValuesLast() {
        let ascending = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [AnalyticsSort(field: "comments", direction: .ascending)],
            fields: fields
        )
        #expect(ascending.map(\.id) == ["T-3", "T-2", "T-1", "T-4"])

        let descending = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [AnalyticsSort(field: "comments", direction: .descending)],
            fields: fields
        )
        #expect(descending.map(\.id) == ["T-1", "T-2", "T-3", "T-4"])
    }

    @Test func rowsSortTextCaseInsensitively() {
        let sorted = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [AnalyticsSort(field: "title", direction: .ascending)],
            fields: fields
        )
        #expect(sorted.map(\.id) == ["T-1", "T-2", "T-4", "T-3"])
    }

    @Test func rowsSortChoicesByOptionOrder() {
        let sorted = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [AnalyticsSort(field: "column", direction: .ascending)],
            fields: fields
        )
        #expect(sorted.map(\.id) == ["T-2", "T-1", "T-4", "T-3"])
    }

    @Test func rowsSortBySeveralFieldsAndIgnoreUnknown() {
        let sorted = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [
                AnalyticsSort(field: "quadrant", direction: .ascending),
                AnalyticsSort(field: "title", direction: .ascending),
            ],
            fields: fields
        )
        #expect(sorted.map(\.id) == ["T-1", "T-2", "T-3", "T-4"])

        let unknown = AnalyticsEngine.sortedRecords(
            tasks(),
            by: [AnalyticsSort(field: "nope")],
            fields: fields
        )
        #expect(unknown.map(\.id) == tasks().map(\.id))
    }

    @Test func groupsSortByLabelAndValue() {
        let groups = AnalyticsEngine.group(tasks(), by: "who", fields: fields)
        let byLabel = AnalyticsEngine.sortedGroups(groups, by: .label)
        #expect(byLabel.map(\.label) == ["Иван", "Пётр", "—"])

        let byValueDescending = AnalyticsEngine.sortedGroups(groups, by: .value, direction: .descending)
        #expect(byValueDescending.map(\.label) == ["Иван", "Пётр", "—"])
    }

    // MARK: - Топ-N и лимит

    @Test func topKeepsCountsAndAddsOtherGroup() {
        let groups = AnalyticsEngine.group(tasks(), by: "column", fields: fields)
        let top = AnalyticsEngine.top(groups, limit: 2, otherLabel: "Другое")
        #expect(top.map(\.label) == ["В работе", "Закрыты", "Другое"])
        #expect(top.map(\.count) == [1, 1, 2])
        #expect(top.last?.key == "other")
        #expect(top.last?.share == 0.5)
        #expect(top.last?.measure == .number(2))
    }

    @Test func topMergesSumsAndAverages() {
        let sums = AnalyticsEngine.group(tasks(), by: "column", fields: fields, measure: .sum, measureField: "comments")
        let topSum = AnalyticsEngine.top(sums, limit: 2, otherLabel: "Прочее")
        #expect(topSum.map(\.label) == ["В работе", "Новые", "Прочее"])
        #expect(topSum.last?.measure == .number(0))
        #expect(topSum.last?.count == 2)

        let averages = AnalyticsEngine.group(
            tasks(),
            by: "column",
            fields: fields,
            measure: .average,
            measureField: "comments"
        )
        let topAverage = AnalyticsEngine.top(averages, limit: 2, otherLabel: "Прочее")
        #expect(topAverage.last?.measure == .number(0))
    }

    @Test func topWithBiggerLimitReturnsGroups() {
        let groups = AnalyticsEngine.group(tasks(), by: "who", fields: fields)
        #expect(AnalyticsEngine.top(groups, limit: 0) == groups)
        #expect(AnalyticsEngine.top(groups, limit: 9) == groups)
    }

    @Test func tableLimitKeepsTotalRows() {
        let report = AnalyticsReport(
            id: "r",
            title: "Все",
            source: AnalyticsSourceID.tasks,
            columns: ["id", "title"],
            sort: [AnalyticsSort(field: "title")]
        )
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: tasks(),
            fields: fields,
            limit: 2,
            calendar: calendar,
            now: now
        )
        #expect(table.rows.map(\.recordID) == ["T-1", "T-2"])
        #expect(table.totalRows == 4)
        #expect(table.columns.map(\.field) == ["id", "title"])
    }

    // MARK: - Отчёт, пустые данные и неизвестные поля

    @Test func evaluateWithoutLimitReturnsAllRowsInSortOrder() {
        let report = AnalyticsReport(
            id: "r",
            title: "Задачи",
            source: AnalyticsSourceID.tasks,
            columns: ["title", "column", "closed"]
        )
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: tasks(),
            fields: fields,
            calendar: calendar,
            now: now
        )
        #expect(table.rows.map(\.recordID) == ["T-1", "T-2", "T-3", "T-4"])
        #expect(table.rows[0].cells == [.text("Alpha"), .reference(id: "work", title: "В работе"), .date(date("2026-12-20"))])
        #expect(table.issues.isEmpty)
    }

    @Test func evaluateReportsUnknownFieldsWithoutThrowing() {
        let report = AnalyticsReport(
            id: "r",
            title: "Сломанный",
            source: AnalyticsSourceID.tasks,
            filter: .and([
                AnalyticsCondition(field: "nope", op: .equals, value: .text("x")),
            ]),
            columns: ["title", "nope"],
            sort: [AnalyticsSort(field: "nope")]
        )
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: tasks(),
            fields: fields,
            calendar: calendar,
            now: now
        )
        #expect(table.columns.map(\.field) == ["title"])
        #expect(table.rows.isEmpty)
        #expect(table.issues.contains(.unknownField("nope")))
        #expect(table.issues.count == 1)
    }

    @Test func evaluateReportsInvalidOperator() {
        let report = AnalyticsReport(
            id: "r",
            title: "Дата",
            source: AnalyticsSourceID.tasks,
            filter: .and([
                AnalyticsCondition(field: "closed", op: .equals, value: .date(date("2026-12-20"))),
            ]),
            columns: ["id"]
        )
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: tasks(),
            fields: fields,
            calendar: calendar,
            now: now
        )
        #expect(table.issues == [.invalidCondition("closed")])
        #expect(table.totalRows == 0)
    }

    @Test func evaluateUnknownSourceReturnsIssue() {
        let report = AnalyticsReport(id: "r", title: "Оплаты", source: "payments")
        let table = AnalyticsEngine.evaluate(report: report, facts: .empty)
        #expect(table.issues == [.unknownSource("payments")])
        #expect(table.rows.isEmpty)
        #expect(table.totalRows == 0)
    }

    @Test func emptyDataGivesEmptyTable() {
        let report = AnalyticsReport(id: "r", title: "Пусто", source: AnalyticsSourceID.tasks, columns: ["title"])
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: [],
            fields: fields,
            calendar: calendar,
            now: now
        )
        #expect(table.isEmpty)
        #expect(table.columns.count == 1)
        #expect(table.totalRows == 0)
        #expect(table.issues.isEmpty)
    }

    @Test func duplicateColumnsAreDropped() {
        let report = AnalyticsReport(
            id: "r",
            title: "Дубли",
            source: AnalyticsSourceID.tasks,
            columns: ["title", "title", "id"]
        )
        let table = AnalyticsEngine.evaluate(
            report: report,
            records: tasks(),
            fields: fields,
            calendar: calendar,
            now: now
        )
        #expect(table.columns.map(\.field) == ["title", "id"])
        #expect(table.rows[0].cells.count == 2)
    }

    // MARK: - Факты из моделей

    private var customTaskFields: [TaskFieldDefinition] {
        [
            TaskFieldDefinition(id: "F-n", title: "Бюджет", kind: .number),
            TaskFieldDefinition(id: "F-d", title: "Старт", kind: .date),
            TaskFieldDefinition(id: "F-c", title: "Флаг", kind: .checkbox),
            TaskFieldDefinition(id: "F-s", title: "Статус", kind: .choice, options: ["A", "B"]),
        ]
    }

    private func card() -> WorkCard {
        WorkCard(
            id: "T-1",
            title: "Задача",
            column: .work,
            quadrant: 2,
            who: " Иван ",
            comments: 2,
            description: "   ",
            branches: [TaskBranch(kind: .customer, name: " Мир ")],
            artifacts: [ArtifactLink(id: "a-1", title: "ТЗ")],
            closed: "2026-12-20",
            customFields: [
                "F-n": "12,5",
                "F-d": "2026-12-01",
                "F-c": "1",
                "F-s": "A",
            ]
        )
    }

    @Test func taskFactsCoverBuiltInAndCustomFields() {
        let record = AnalyticsFactsBuilder.taskRecords([card()], taskFields: customTaskFields).first
        #expect(record?.id == "T-1")
        #expect(record?.value("title") == .text("Задача"))
        #expect(record?.value("column") == .reference(id: "work", title: "В работе"))
        #expect(record?.value("quadrant") == .reference(id: "2", title: "2"))
        #expect(record?.value("who") == .text("Иван"))
        #expect(record?.value("comments") == .number(2))
        #expect(record?.value("description") == AnalyticsValue.none)
        #expect(record?.value("closed") == .date(date("2026-12-20")))
        #expect(record?.value("branches") == .multiReference([
            AnalyticsReference(id: "customer:Мир", title: "Заказчик: Мир"),
        ]))
        #expect(record?.value("artifacts") == .multiReference([
            AnalyticsReference(id: "a-1", title: "ТЗ"),
        ]))
        #expect(record?.value(AnalyticsCatalog.taskFieldID("F-n")) == .number(12.5))
        #expect(record?.value(AnalyticsCatalog.taskFieldID("F-d")) == .date(date("2026-12-01")))
        #expect(record?.value(AnalyticsCatalog.taskFieldID("F-c")) == .bool(true))
        #expect(record?.value(AnalyticsCatalog.taskFieldID("F-s")) == .reference(id: "A", title: "A"))
    }

    @Test func customFieldParsingSkipsInvalidValues() {
        #expect(AnalyticsFactsBuilder.customValue("  ", kind: .number) == nil)
        #expect(AnalyticsFactsBuilder.customValue("abc", kind: .number) == nil)
        #expect(AnalyticsFactsBuilder.customValue("2026-02-30", kind: .date) == nil)
        #expect(AnalyticsFactsBuilder.customValue("maybe", kind: .checkbox) == nil)
        #expect(AnalyticsFactsBuilder.customValue("false", kind: .checkbox) == .bool(false))
        #expect(AnalyticsFactsBuilder.customValue("0", kind: .checkbox) == .bool(false))
    }

    private func projects() -> [ContractNode] {
        [
            ContractNode(
                id: "P-1",
                kind: .contract,
                title: "Проект Один",
                artifacts: [ArtifactLink(id: "a-1", title: "Договор.pdf")],
                participants: [
                    ProjectParticipant(kind: .company, entityID: "c-1", role: .customer),
                    ProjectParticipant(kind: .person, entityID: "p-1", role: .employee),
                ],
                children: [
                    ContractNode(id: "P-1-a", kind: .amendment, title: "ДС №1"),
                    ContractNode(
                        id: "P-1-e",
                        kind: .epic,
                        title: "Эпик",
                        children: [
                            ContractNode(id: "P-1-w", kind: .work, title: "Работа"),
                        ]
                    ),
                ]
            ),
        ]
    }

    @Test func projectFactsFlattenTreeAndCountChildren() {
        let companies = [
            Company(id: "c-1", name: "Альфа", kind: .customer),
            Company(id: "c-2", name: "Бета", kind: .vendor),
        ]
        let people = [
            Person(id: "p-1", name: "Иван", kind: .employee, companyID: "c-1"),
            Person(id: "p-2", name: "Пётр", kind: .contractor),
        ]
        let facts = AnalyticsFactsBuilder.build(
            cards: [],
            projects: projects(),
            companies: companies,
            people: people,
            artifacts: ArtifactsMap(),
            taskFields: []
        )

        #expect(facts.projects.map(\.id) == ["P-1", "P-1-a", "P-1-e", "P-1-w"])
        let root = facts.projects[0]
        #expect(root.value("title") == .text("Проект Один"))
        #expect(root.value("kind") == .reference(id: "contract", title: ContractNodeKind.contract.title))
        #expect(root.value("project") == .reference(id: "P-1", title: "Проект Один"))
        #expect(root.value("documents") == .number(2))
        #expect(root.value("epics") == .number(1))
        #expect(root.value("participantsCount") == .number(2))
        #expect(root.value("customers") == .multiReference([
            AnalyticsReference(id: "company:c-1", title: "Альфа"),
        ]))
        #expect(root.value("artifacts") == .multiReference([
            AnalyticsReference(id: "a-1", title: "Договор.pdf"),
        ]))

        let amendment = facts.projects[1]
        #expect(amendment.value("project") == .reference(id: "P-1", title: "Проект Один"))
        #expect(amendment.value("documents") == .number(0))
        #expect(amendment.value("customers") == AnalyticsValue.none)

        #expect(facts.projects[2].value("epics") == .number(0))
        #expect(facts.projects[2].value("documents") == .number(1))

        let company = facts.companies.first { $0.id == "c-1" }
        #expect(company?.value("peopleCount") == .number(1))
        #expect(company?.value("projectsCount") == .number(1))
        #expect(company?.value("hasAvatar") == .bool(false))

        let otherCompany = facts.companies.first { $0.id == "c-2" }
        #expect(otherCompany?.value("peopleCount") == .number(0))
        #expect(otherCompany?.value("projectsCount") == .number(0))

        let person = facts.people.first { $0.id == "p-1" }
        #expect(person?.value("company") == .reference(id: "c-1", title: "Альфа"))
        #expect(facts.people.first { $0.id == "p-2" }?.value("company") == AnalyticsValue.none)
    }

    @Test func artifactFactsCarrySizeAndDates() {
        let calendarWithUTC = calendar
        let added = calendarWithUTC.date(
            from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)
        )!.timeIntervalSince1970
        let modified = calendarWithUTC.date(
            from: DateComponents(year: 2026, month: 12, day: 22, hour: 12)
        )!.timeIntervalSince1970
        let map = ArtifactsMap(entries: [
            "a-1": ArtifactRecord(
                id: "a-1",
                title: "Документ",
                path: "/tmp/a",
                kind: "com.adobe.pdf",
                size: 1024,
                modified: modified,
                added: added
            ),
            "a-2": ArtifactRecord(id: "a-2", title: "Папка", path: "/tmp/b", kind: "public.folder", size: nil, added: added),
        ])

        let records = AnalyticsFactsBuilder.artifactRecords(map, calendar: calendarWithUTC)
        let byID = Dictionary(uniqueKeysWithValues: records.map { ($0.id, $0) })
        #expect(byID["a-1"]?.value("size") == .number(1024))
        #expect(byID["a-1"]?.value("added") == .date(date("2026-12-20")))
        #expect(byID["a-1"]?.value("modified") == .date(date("2026-12-22")))
        #expect(byID["a-2"]?.value("size") == AnalyticsValue.none)
        #expect(byID["a-2"]?.value("kind") == .text("public.folder"))
    }

    // MARK: - Модель и кэш

    @Test @MainActor func factsAreCachedUntilDataChanges() {
        var snapshot = AvedoSnapshot.empty
        snapshot.settings.taskFields = customTaskFields
        snapshot.cards = [card()]
        let model = AvedoModel(snapshot: snapshot, store: nil)

        #expect(model.analyticsFacts.tasks.count == 1)
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == 1)

        model.cards = model.cards + [
            WorkCard(id: "T-2", title: "Вторая", column: .new, quadrant: 1),
        ]
        #expect(model.analyticsFacts.tasks.count == 2)
        #expect(model.analyticsFactsBuilds == 2)

        model.taskFields = customTaskFields + [
            TaskFieldDefinition(id: "F-x", title: "Новое поле", kind: .text),
        ]
        _ = model.analyticsFacts
        #expect(model.analyticsFactsBuilds == 3)
    }

    @Test @MainActor func modelEvaluatesReportAndHandlesUnknownField() {
        var snapshot = AvedoSnapshot.empty
        snapshot.settings.taskFields = customTaskFields
        snapshot.cards = [card()]
        let model = AvedoModel(snapshot: snapshot, store: nil)

        let report = AnalyticsReport(
            id: "r",
            title: "Активные",
            source: AnalyticsSourceID.tasks,
            filter: .and([
                AnalyticsCondition(field: "column", op: .notEquals, value: .reference(id: "done")),
            ]),
            columns: ["id", "title", "who"],
            sort: [AnalyticsSort(field: "title")]
        )
        let table = model.analyticsTable(for: report)
        #expect(table.rows.map(\.recordID) == ["T-1"])
        #expect(table.rows.first?.cells == [
            .text("T-1"),
            .text("Задача"),
            .text("Иван"),
        ])

        let broken = model.analyticsTable(
            for: AnalyticsReport(id: "b", title: "Сломанный", source: AnalyticsSourceID.tasks, columns: ["nope"])
        )
        #expect(broken.issues == [.unknownField("nope")])
        #expect(broken.rows.count == 1)

        let taskSource = model.analyticsSources.first { $0.id == AnalyticsSourceID.tasks }
        #expect(taskSource?.field("custom.F-n")?.type == .number)
        #expect(model.analyticsRecords(for: "payments").isEmpty)
    }
}
