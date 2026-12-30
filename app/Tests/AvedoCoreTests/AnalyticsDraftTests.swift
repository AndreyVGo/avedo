import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct AnalyticsDraftTests {
    private var taskFields: [String: AnalyticsFieldDescriptor] {
        AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.tasks)
    }

    private func draft(_ conditions: [AnalyticsReportDraft.Condition]) -> AnalyticsReportDraft {
        var draft = AnalyticsReportDraft(
            report: AnalyticsReport(id: "report-1", title: "Проверка", source: AnalyticsSourceID.tasks)
        )
        draft.conditions = conditions
        return draft
    }

    @Test func validConditionsBecomeTypedConditionValues() throws {
        let draft = draft([
            .init(field: "column", op: .notEquals, values: ["done"]),
            .init(field: "comments", op: .greaterThan, values: ["2"]),
            .init(field: "closed", op: .between, values: ["2026-01-01", "2026-01-31"]),
            .init(field: "title", op: .contains, values: ["счёт"]),
        ])

        let report = draft.report(fields: taskFields)
        let conditions = report.filter.conditions

        #expect(conditions.count == 4)
        #expect(conditions[0].values == [.reference(id: "done", title: "done")])
        #expect(conditions[1].values == [.number(2)])
        #expect(conditions[2].values.count == 2)
        #expect(conditions[2].values.first?.dateValue?.iso == "2026-01-01")
        #expect(conditions[3].values == [.text("счёт")])
    }

    @Test func invalidValuesAndOperatorsAreDropped() {
        let conditions: [AnalyticsReportDraft.Condition] = [
            .init(field: "comments", op: .greaterThan, values: ["много"]),
            .init(field: "closed", op: .onDay, values: ["2026-13-01"]),
            .init(field: "comments", op: .contains, values: ["1"]),
            .init(field: "closed", op: .between, values: ["2026-01-01"]),
            .init(field: "title", op: .isEmpty),
        ]
        let draft = draft(conditions)

        #expect(!draft.isValid(conditions[0], fields: taskFields))
        #expect(!draft.isValid(conditions[1], fields: taskFields))
        #expect(!draft.isValid(conditions[2], fields: taskFields))
        #expect(!draft.isValid(conditions[3], fields: taskFields))
        #expect(draft.isValid(conditions[4], fields: taskFields))

        let report = draft.report(fields: taskFields)
        #expect(report.filter.conditions.count == 1)
        #expect(report.filter.conditions.first?.op == .isEmpty)
    }

    @Test func emptyTextValueIsInvalidButEmptyOperatorNeedsNoValue() {
        let emptyText = AnalyticsReportDraft.Condition(field: "title", op: .equals, values: ["   "])
        let isEmpty = AnalyticsReportDraft.Condition(field: "title", op: .isEmpty)

        #expect(!AnalyticsReportDraft(report: AnalyticsReport(id: "r", title: "t", source: "tasks"))
            .isValid(emptyText, fields: taskFields))
        #expect(AnalyticsReportDraft(report: AnalyticsReport(id: "r", title: "t", source: "tasks"))
            .isValid(isEmpty, fields: taskFields))
    }

    @Test func choiceInListSplitsCommaSeparatedValues() {
        let condition = AnalyticsReportDraft.Condition(
            field: "column",
            op: .inList,
            values: ["new, work"]
        )
        let draft = draft([condition])

        let report = draft.report(fields: taskFields)
        let saved = report.filter.conditions.first
        #expect(saved?.values.count == 2)
        #expect(saved?.values[0].referenceValue?.id == "new")
        #expect(saved?.values[1].referenceValue?.id == "work")
    }

    @Test func unknownFieldConditionIsPreservedWithOriginalValues() throws {
        let original = AnalyticsCondition(field: "nope", op: .equals, value: .text("значение"))
        let report = AnalyticsReport(
            id: "report-1",
            title: "Старый",
            source: AnalyticsSourceID.tasks,
            filter: .and([original])
        )

        let draft = AnalyticsReportDraft(report: report)
        let condition = try #require(draft.conditions.first)
        #expect(draft.isUnknownField(condition, fields: taskFields))
        #expect(!draft.isValid(condition, fields: taskFields))

        let saved = draft.report(fields: taskFields)
        #expect(saved.filter.conditions == [original])
    }

    @Test func columnsKeepOrderAndUnknownColumns() {
        var draft = AnalyticsReportDraft(
            report: AnalyticsReport(
                id: "report-1",
                title: "Колонки",
                source: AnalyticsSourceID.tasks,
                columns: ["title", "who", "nope"]
            )
        )
        draft.columns.removeAll { $0 == "title" }
        draft.columns.append("title")

        let report = draft.report(fields: taskFields)
        #expect(report.columns == ["who", "nope", "title"])
    }

    @Test func sortIsPreservedInOrder() {
        var draft = AnalyticsReportDraft(
            report: AnalyticsReport(
                id: "report-1",
                title: "Сортировка",
                source: AnalyticsSourceID.tasks
            )
        )
        draft.sort = [
            AnalyticsSort(field: "quadrant", direction: .descending),
            AnalyticsSort(field: "title"),
        ]

        #expect(draft.report(fields: taskFields).sort == draft.sort)
    }

    @Test func defaultColumnsSkipIDAndTakeThreeFields() {
        #expect(
            AnalyticsReportDraft.defaultColumns(AnalyticsCatalog.fields(for: AnalyticsSourceID.tasks))
                == ["title", "column", "quadrant"]
        )
        #expect(
            AnalyticsReportDraft.defaultColumns(AnalyticsCatalog.fields(for: AnalyticsSourceID.reminders))
                == ["title", "notes", "completed"]
        )
    }

    @Test func changeSourceClearsOldConditionsAndPicksNewColumns() {
        var draft = draft([.init(field: "title", op: .contains, values: ["a"])])
        draft.sort = [AnalyticsSort(field: "title")]

        draft.changeSource(AnalyticsSourceID.companies, fields: AnalyticsCatalog.fields(for: AnalyticsSourceID.companies))

        #expect(draft.source == AnalyticsSourceID.companies)
        #expect(draft.conditions.isEmpty)
        #expect(draft.sort.isEmpty)
        #expect(draft.columns == ["name", "kind", "email"])
    }

    @Test func emptySourceGivesEmptyTable() {
        let model = AvedoModel(snapshot: .sample(), store: nil)
        var draft = AnalyticsReportDraft(
            report: AnalyticsReport(
                id: "report-calendar",
                title: "Календарь",
                source: AnalyticsSourceID.calendarEvents
            )
        )
        draft.columns = ["title", "starts"]

        let report = draft.report(fields: AnalyticsCatalog.fieldMap(for: AnalyticsSourceID.calendarEvents))
        let table = model.analyticsTable(for: report)

        #expect(table.rows.isEmpty)
        #expect(table.totalRows == 0)
        #expect(table.issues.isEmpty)
    }

    @Test func draftCountsRowsOfSampleAvedo() {
        let model = AvedoModel(snapshot: .sample(), store: nil)
        let draft = AnalyticsReportDraft(
            report: AnalyticsReport(
                id: "report-all",
                title: "Все задачи",
                source: AnalyticsSourceID.tasks,
                columns: ["title"]
            )
        )
        let report = draft.report(fields: model.analyticsFieldMap(for: AnalyticsSourceID.tasks))
        let table = model.analyticsTable(for: report)

        #expect(table.totalRows == model.analyticsFacts.tasks.count)
        #expect(table.rows.count == table.totalRows)
    }

    @Test func rawValueCoversAllValueKinds() {
        #expect(AnalyticsReportDraft.rawValue(.none) == "")
        #expect(AnalyticsReportDraft.rawValue(.text("abc")) == "abc")
        #expect(AnalyticsReportDraft.rawValue(.number(1234.5)) == "1234.5")
        #expect(AnalyticsReportDraft.rawValue(.date(AnalyticsDate(iso: "2026-01-02")!)) == "2026-01-02")
        #expect(AnalyticsReportDraft.rawValue(.bool(true)) == "true")
        #expect(AnalyticsReportDraft.rawValue(.bool(false)) == "false")
        #expect(AnalyticsReportDraft.rawValue(.reference(id: "x", title: "Показ")) == "Показ")
        #expect(AnalyticsReportDraft.rawValue(.multiReference([
            AnalyticsReference(id: "a", title: "A"),
            AnalyticsReference(id: "b", title: "B"),
        ])) == "A, B")
    }

    @Test func parseCoversTextNumbersDatesBooleansChoicesAndReferences() {
        #expect(AnalyticsReportDraft.parse("  строка ", type: .text) == .text("строка"))
        #expect(AnalyticsReportDraft.parse("1234,5", type: .number) == .number(1234.5))
        #expect(AnalyticsReportDraft.parse("100", type: .money) == .number(100))
        #expect(AnalyticsReportDraft.parse("2026-01-02", type: .date)?.dateValue?.iso == "2026-01-02")
        for value in ["true", "1", "да", "yes", "TRUE"] {
            #expect(AnalyticsReportDraft.parse(value, type: .bool) == .bool(true))
        }
        for value in ["false", "0", "нет", "no", "FALSE"] {
            #expect(AnalyticsReportDraft.parse(value, type: .bool) == .bool(false))
        }
        #expect(AnalyticsReportDraft.parse("может быть", type: .bool) == nil)
        #expect(AnalyticsReportDraft.parse("   ", type: .text) == nil)
        #expect(AnalyticsReportDraft.parse("2026-13-40", type: .date) == nil)
        #expect(AnalyticsReportDraft.parse("not-a-number", type: .number) == nil)
        #expect(AnalyticsReportDraft.parse("one", type: .choice) == .reference(id: "one", title: "one"))
        #expect(AnalyticsReportDraft.parse("one", type: .reference) == .reference(id: "one", title: "one"))
        #expect(AnalyticsReportDraft.parse("a, b,, c", type: .multiReference) == .multiReference([
            AnalyticsReference(id: "a", title: "a"),
            AnalyticsReference(id: "b", title: "b"),
            AnalyticsReference(id: "c", title: "c"),
        ]))
        #expect(AnalyticsReportDraft.parse(" , , ", type: .multiReference) == nil)
    }

    @Test func conditionValuesHandleScalarRangesAndLists() {
        let scalar = AnalyticsReportDraft.Condition(field: "comments", op: .greaterThan, values: ["1", "2"])
        #expect(AnalyticsReportDraft.conditionValues(scalar, type: .number) == [.number(1)])
        let scalarInvalid = AnalyticsReportDraft.Condition(field: "comments", op: .greaterThan, values: ["много"])
        #expect(AnalyticsReportDraft.conditionValues(scalarInvalid, type: .number).isEmpty)
        let range = AnalyticsReportDraft.Condition(field: "closed", op: .between, values: ["2026-01-01", "2026-01-31", "лишнее"])
        let rangeValues = AnalyticsReportDraft.conditionValues(range, type: .date)
        #expect(rangeValues.count == 2)
        #expect(rangeValues.first?.dateValue?.iso == "2026-01-01")
        let list = AnalyticsReportDraft.Condition(field: "column", op: .notInList, values: ["a, b", " , c "])
        #expect(AnalyticsReportDraft.conditionValues(list, type: .choice).count == 3)
        let emptyList = AnalyticsReportDraft.Condition(field: "column", op: .inList, values: [" , "])
        #expect(AnalyticsReportDraft.conditionValues(emptyList, type: .choice).isEmpty)
    }

    @Test func reportValidationCoversRangeListEmptyAndUnknownFields() {
        let valid = draft([
            .init(field: "comments", op: .between, values: ["1", "2"]),
            .init(field: "comments", op: .between, values: ["1"]),
            .init(field: "comments", op: .between, values: ["1", "много"]),
            .init(field: "column", op: .inList, values: ["new, work"]),
            .init(field: "column", op: .inList, values: [" , "]),
            .init(field: "title", op: .equals, values: ["   "]),
            .init(field: "title", op: .equals, values: ["ok"]),
            .init(field: "nope", op: .equals, values: ["x"], original: nil),
        ])
        #expect(valid.isValid(valid.conditions[0], fields: taskFields))
        #expect(!valid.isValid(valid.conditions[1], fields: taskFields))
        #expect(!valid.isValid(valid.conditions[2], fields: taskFields))
        #expect(valid.isValid(valid.conditions[3], fields: taskFields))
        #expect(!valid.isValid(valid.conditions[4], fields: taskFields))
        #expect(!valid.isValid(valid.conditions[5], fields: taskFields))
        #expect(valid.isValid(valid.conditions[6], fields: taskFields))
        #expect(!valid.isValid(valid.conditions[7], fields: taskFields))

        let saved = valid.report(fields: taskFields)
        #expect(saved.filter.conditions.count == 3)
        #expect(saved.filter.conditions.map(\.op) == [.between, .inList, .equals])
        #expect(saved.filter.conditions[2].values == [.text("ok")])
    }

    @Test func reportPreservesGroupsExtrasAndChangeSourceNoOps() {
        let group = AnalyticsFilterGroup(
            combinator: .or,
            conditions: [AnalyticsCondition(field: "title", op: .contains, value: .text("x"))]
        )
        var draft = AnalyticsReportDraft(
            report: AnalyticsReport(
                id: "r1",
                title: "Группы",
                source: AnalyticsSourceID.tasks,
                filter: AnalyticsFilterGroup(combinator: .and, conditions: [], groups: [group]),
                modified: 123,
                extras: ["note": .string("meta")]
            )
        )
        #expect(draft.groups == [group])
        #expect(draft.modified == 123)
        #expect(draft.extras["note"] == .string("meta"))

        let sameSource = draft
        draft.changeSource(AnalyticsSourceID.tasks, fields: AnalyticsCatalog.fields(for: AnalyticsSourceID.tasks))
        #expect(draft == sameSource)

        let report = draft.report(fields: taskFields)
        #expect(report.filter.groups == [group])
        #expect(report.modified == 123)
        #expect(report.extras["note"] == AnalyticsJSON.string("meta"))
    }

    @Test func defaultColumnsFallBackToAllFieldsWhenFewerThanThreeNonIDFields() {
        let fields = [
            AnalyticsFieldDescriptor(id: "id", title: "ID", type: .text),
            AnalyticsFieldDescriptor(id: "title", title: "Название", type: .text),
        ]
        #expect(AnalyticsReportDraft.defaultColumns(fields) == ["id", "title"])
        #expect(AnalyticsReportDraft.defaultColumns([]).isEmpty)
    }
}
