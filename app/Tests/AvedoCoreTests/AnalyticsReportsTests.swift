import Foundation
import Testing
@testable import AvedoCore

@MainActor
struct AnalyticsReportsTests {
    @Test func createAddsReportSelectsItAndPersists() {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)

        let report = model.createAnalyticsReport()

        #expect(!report.id.isEmpty)
        #expect(report.title == deskLocalized("Новый отчёт"))
        #expect(report.source == AnalyticsSourceID.tasks)
        #expect(report.columns == model.analyticsDefaultColumns(for: AnalyticsSourceID.tasks))
        #expect(report.modified != nil)
        #expect(model.analyticsReports.map(\.id) == [report.id])
        #expect(model.analyticsSelectedReportID == report.id)
        #expect(model.analyticsSelectedReport == report)
        #expect(store.analyticsSaves == 1)
        #expect(store.analyticsFile.version == AnalyticsFile.currentVersion)
        #expect(store.analyticsFile.selectedReport == report.id)
        #expect(store.analyticsFile.reports.map(\.id) == [report.id])
    }

    @Test func analyticsChangesStayOutOfTaskUndoAndSnapshot() {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let cards = model.cards
        let baseline = store.fullSaves
        let baselineSnapshot = store.snapshot

        let report = model.createAnalyticsReport()
        var changed = report
        changed.title = "Активные"
        model.updateAnalyticsReport(changed)
        model.duplicateAnalyticsReport(report.id)
        model.deleteAnalyticsReport(report.id)

        #expect(model.canUndo == false)
        #expect(model.cards == cards)
        #expect(store.fullSaves == baseline)
        #expect(store.snapshot == baselineSnapshot)
    }

    @Test func updateReplacesReportKeepsExtrasAndStampsTime() throws {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.title = "Активные по людям"
        edited.filter = .and([
            AnalyticsCondition(field: "column", op: .notEquals, value: .reference(id: "done")),
            AnalyticsCondition(field: "who", op: .equals, value: .text("Иван Петров")),
        ])
        edited.columns = ["title", "column", "who"]
        edited.sort = [AnalyticsSort(field: "title")]
        edited.extras = ["period": .string("quarter")]

        model.updateAnalyticsReport(edited)

        let saved = try #require(model.analyticsReport(report.id))
        #expect(saved.title == "Активные по людям")
        #expect(saved.filter.conditions.count == 2)
        #expect(saved.columns == ["title", "column", "who"])
        #expect(saved.sort == [AnalyticsSort(field: "title")])
        #expect(saved.extras["period"] == .string("quarter"))
        #expect((saved.modified ?? 0) >= (report.modified ?? 0))
        #expect(store.analyticsSaves == 2)
        #expect(store.analyticsFile.reports.first?.title == "Активные по людям")
    }

    @Test func duplicateCopiesValuesAndSelectsCopy() throws {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let report = model.createAnalyticsReport()
        var edited = report
        edited.filter = .or([AnalyticsCondition(field: "quadrant", op: .equals, value: .reference(id: "1"))])
        edited.columns = ["title", "quadrant"]
        edited.sort = [AnalyticsSort(field: "quadrant", direction: .descending)]
        model.updateAnalyticsReport(edited)

        let copy = try #require(model.duplicateAnalyticsReport(report.id))

        #expect(copy.id != report.id)
        #expect(copy.title == String(format: deskLocalized("Копия: %@"), edited.title))
        #expect(copy.source == edited.source)
        #expect(copy.filter == edited.filter)
        #expect(copy.columns == edited.columns)
        #expect(copy.sort == edited.sort)
        #expect(model.analyticsReports.count == 2)
        #expect(model.analyticsSelectedReportID == copy.id)
        #expect(model.analyticsReport(report.id) != nil)
    }

    @Test func deleteRemovesReportAndClearsSelection() {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let first = model.createAnalyticsReport(title: "Первый")
        let second = model.createAnalyticsReport(title: "Второй")
        model.selectAnalyticsReport(first.id)

        model.deleteAnalyticsReport(first.id)

        #expect(model.analyticsReports.map(\.id) == [second.id])
        #expect(model.analyticsSelectedReportID == nil)
        #expect(model.analyticsSelectedReport == nil)
        #expect(store.analyticsFile.reports.map(\.id) == [second.id])

        model.deleteAnalyticsReport("report-нет")
        #expect(model.analyticsReports.map(\.id) == [second.id])
    }

    @Test func selectionIsSavedAndUnknownSelectionClearsView() {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let report = model.createAnalyticsReport()

        model.selectAnalyticsReport(nil)
        #expect(model.analyticsSelectedReport == nil)
        #expect(store.analyticsFile.selectedReport == nil)

        model.selectAnalyticsReport(report.id)
        #expect(store.analyticsFile.selectedReport == report.id)

        model.selectAnalyticsReport("report-нет")
        #expect(model.analyticsSelectedReportID == nil)
        #expect(model.analyticsSelectedReport == nil)
    }

    @Test func reportsSurviveRestart() throws {
        let store = TestAvedoStore()
        let first = AvedoModel.opening(store: store)
        var report = first.createAnalyticsReport(title: "После перезапуска")
        report.filter = .and([AnalyticsCondition(field: "comments", op: .greaterThan, value: .number(0))])
        report.columns = ["title", "comments"]
        report.sort = [AnalyticsSort(field: "comments", direction: .descending)]
        first.updateAnalyticsReport(report)
        let savedID = report.id

        let second = AvedoModel.opening(store: store)

        let restored = try #require(second.analyticsReport(savedID))
        #expect(restored.title == "После перезапуска")
        #expect(restored.filter.conditions.count == 1)
        #expect(restored.columns == ["title", "comments"])
        #expect(restored.sort == [AnalyticsSort(field: "comments", direction: .descending)])
        #expect(second.analyticsSelectedReportID == savedID)
        #expect(second.analyticsSelectedReport?.id == savedID)
    }

    @Test func storeFailureIsReportedAndMemoryKeepsReport() {
        let store = TestAvedoStore(failing: true)
        let model = AvedoModel(snapshot: .sample(), store: store)

        let report = model.createAnalyticsReport()

        #expect(model.analyticsReports.map(\.id) == [report.id])
        #expect(model.storageNote != nil)
    }

    @Test func unknownSourceReportStaysAndDegradesToEmptyTable() throws {
        let store = TestAvedoStore()
        let model = AvedoModel(snapshot: .sample(), store: store)
        let unknown = AnalyticsReport(
            id: "report-payments",
            title: "Оплаты",
            source: "payments",
            columns: ["amount"]
        )
        store.analyticsFile = AnalyticsFile(selectedReport: nil, reports: [unknown])
        let reloaded = AvedoModel(snapshot: .sample(), store: store)

        let report = try #require(reloaded.analyticsReport("report-payments"))
        #expect(report.source == "payments")
        #expect(reloaded.analyticsSourceTitle("payments") == "payments")

        let table = reloaded.analyticsTable(for: report)
        #expect(table.rows.isEmpty)
        #expect(table.totalRows == 0)
        #expect(table.issues.contains(.unknownSource("payments")))
    }
}
