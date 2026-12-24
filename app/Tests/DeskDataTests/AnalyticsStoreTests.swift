import DeskCore
import DeskData
import Foundation
import Testing

@MainActor
struct AnalyticsStoreTests {
    private func report(
        id: String = "report-1",
        title: String = "Активные",
        extras: [String: AnalyticsJSON] = [:]
    ) -> AnalyticsReport {
        AnalyticsReport(
            id: id,
            title: title,
            source: AnalyticsSourceID.tasks,
            filter: .and([
                AnalyticsCondition(field: "who", op: .equals, value: .text("Иван Петров")),
            ]),
            columns: ["title", "who", "closed"],
            sort: [AnalyticsSort(field: "title", direction: .descending)],
            modified: 1_700_000_000,
            extras: extras
        )
    }

    private func chart(
        id: String = "chart-1",
        extras: [String: AnalyticsJSON] = [:]
    ) -> AnalyticsChart {
        AnalyticsChart(
            id: id,
            title: "Нагрузка",
            report: "report-1",
            kind: .bars,
            groupBy: "who",
            measure: .distinct,
            measureField: "title",
            sort: .label,
            limit: 8,
            extras: extras
        )
    }

    @Test func roundTripKeepsReportsSelectionAndExtras() throws {
        let folder = try makeFolder("analytics")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalyticsStore(directory: folder)
        let file = AnalyticsFile(
            selectedReport: "report-1",
            reports: [
                report(extras: ["period": .string("quarter")]),
                report(id: "report-2", title: "Закрытые"),
            ],
            charts: [chart(extras: ["color": .string("blue")]), chart(id: "chart-2")],
            extras: [
                "dashboards": .array([]),
            ]
        )

        try store.save(file)

        #expect(FileManager.default.fileExists(atPath: store.fileURL.path))
        let loaded = store.load()
        #expect(loaded == file)
        #expect(loaded.version == AnalyticsFile.currentVersion)
        #expect(loaded.selectedReport == "report-1")
        #expect(loaded.reports.map(\.id) == ["report-1", "report-2"])
        #expect(loaded.reports[0].modified == 1_700_000_000)
        #expect(loaded.reports[0].extras["period"] == .string("quarter"))
        #expect(loaded.extras["dashboards"] == .array([]))
        #expect(loaded.charts.map(\.id) == ["chart-1", "chart-2"])
        #expect(loaded.charts[0].extras["color"] == .string("blue"))
        #expect(loaded.charts[0].measure == .distinct)
        #expect(loaded.charts[0].measureField == "title")
        #expect(loaded.charts[0].sort == .label)
        #expect(loaded.charts[0].limit == 8)
    }

    @Test func fileIsWrittenWithOwnerOnlyPermissions() throws {
        let folder = try makeFolder("analytics-mode")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AnalyticsStore(directory: folder)

        try store.save(AnalyticsFile(reports: [report()]))

        let attributes = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let raw = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(raw.hasSuffix("\n"))
        #expect(raw.contains("\"reports\""))
        #expect(raw.contains("\"version\""))
    }

    @Test func unknownIdsAndKeysSurviveReloadAndSave() throws {
        let folder = try makeFolder("analytics-unknown")
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = """
        {
          "version": 1,
          "selectedDashboard": "dash-1",
          "reports": [
            {
              "id": "report-legacy",
              "title": "Старый отчёт",
              "source": "payments",
              "columns": ["amount", "nope"],
              "period": {"kind": "quarter"},
              "chartColor": "blue"
            }
          ],
          "charts": [{"id": "chart-1", "report": "report-legacy"}],
          "dashboards": [{"id": "dash-1", "title": "Деньги"}]
        }
        """
        try Data(raw.utf8).write(to: folder.appendingPathComponent(AnalyticsStore.fileName))
        let store = AnalyticsStore(directory: folder)

        let loaded = store.load()

        #expect(loaded.reports.count == 1)
        #expect(loaded.reports[0].id == "report-legacy")
        #expect(loaded.reports[0].source == "payments")
        #expect(loaded.reports[0].columns == ["amount", "nope"])
        #expect(loaded.reports[0].extras["period"] == .object(["kind": .string("quarter")]))
        #expect(loaded.reports[0].extras["chartColor"] == .string("blue"))
        #expect(loaded.charts.map(\.id) == ["chart-1"])
        #expect(loaded.charts[0].report == "report-legacy")
        #expect(loaded.extras["charts"] == nil)
        #expect(loaded.extras["selectedDashboard"] == .string("dash-1"))

        try store.save(loaded)

        let savedRaw = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(savedRaw.contains("\"charts\""))
        #expect(savedRaw.contains("\"dashboards\""))
        #expect(savedRaw.contains("\"selectedDashboard\""))
        #expect(savedRaw.contains("\"period\""))
        #expect(savedRaw.contains("\"chartColor\""))
        let again = store.load()
        #expect(again == loaded)
    }

    @Test func chartWithUnknownKindAndKeysSurvives() throws {
        let folder = try makeFolder("analytics-chart-future")
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = """
        {
          "version": 1,
          "reports": [],
          "charts": [
            {
              "id": "chart-9",
              "title": "Новая",
              "report": "report-1",
              "kind": "waterfall",
              "groupBy": "who",
              "measure": "median",
              "sort": "label",
              "limit": 12,
              "palette": "brand"
            }
          ]
        }
        """
        try Data(raw.utf8).write(to: folder.appendingPathComponent(AnalyticsStore.fileName))
        let store = AnalyticsStore(directory: folder)

        let loaded = store.load()

        #expect(loaded.charts.count == 1)
        #expect(loaded.charts[0].id == "chart-9")
        #expect(loaded.charts[0].kind == .table)
        #expect(loaded.charts[0].measure == .count)
        #expect(loaded.charts[0].sort == .label)
        #expect(loaded.charts[0].limit == 12)
        #expect(loaded.charts[0].extras["palette"] == .string("brand"))

        try store.save(loaded)

        let again = store.load()
        #expect(again == loaded)
        let savedRaw = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(savedRaw.contains("\"palette\""))
    }

    @Test func chartsOfUnknownFormatStayInExtras() throws {
        let folder = try makeFolder("analytics-chart-raw")
        defer { try? FileManager.default.removeItem(at: folder) }
        let raw = """
        {
          "version": 1,
          "reports": [],
          "charts": [{"title": "Без id"}]
        }
        """
        try Data(raw.utf8).write(to: folder.appendingPathComponent(AnalyticsStore.fileName))
        let store = AnalyticsStore(directory: folder)

        let loaded = store.load()

        #expect(loaded.charts.isEmpty)
        #expect(loaded.extras["charts"] == .array([.object(["title": .string("Без id")])]))

        try store.save(loaded)

        let savedRaw = try String(contentsOf: store.fileURL, encoding: .utf8)
        #expect(savedRaw.contains("Без id"))
        #expect(store.load().extras["charts"] == loaded.extras["charts"])
    }

    @Test func missingFileReadsAsEmptyConfig() throws {
        let folder = try makeFolder("analytics-missing")
        defer { try? FileManager.default.removeItem(at: folder) }

        let loaded = AnalyticsStore(directory: folder).load()

        #expect(loaded == .empty)
        #expect(loaded.version == AnalyticsFile.currentVersion)
        #expect(loaded.reports.isEmpty)
        #expect(loaded.selectedReport == nil)
    }

    @Test func brokenFileReadsAsEmptyConfig() throws {
        let folder = try makeFolder("analytics-broken")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(AnalyticsStore.fileName)
        try Data("{ не json".utf8).write(to: url)

        #expect(AnalyticsStore(directory: folder).load() == .empty)

        try Data(#"{"reports": "нет"}"#.utf8).write(to: url)
        #expect(AnalyticsStore(directory: folder).load() == .empty)
    }

    @Test func versionIsKeptAndMissingVersionDefaultsToOne() throws {
        let folder = try makeFolder("analytics-version")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent(AnalyticsStore.fileName)
        let store = AnalyticsStore(directory: folder)

        try Data(#"{"version": 7, "reports": []}"#.utf8).write(to: url)
        #expect(store.load().version == 7)

        try Data(#"{"reports": []}"#.utf8).write(to: url)
        #expect(store.load().version == AnalyticsFile.currentVersion)
    }

    @Test func fileDeskStoreSavesAnalyticsWithoutTouchingOtherFiles() throws {
        let folder = try makeFolder("analytics-desk")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder)
        let settingsBefore = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        let store = FileDeskStore(directory: folder)
        let file = AnalyticsFile(selectedReport: "report-1", reports: [report()])

        try store.saveAnalytics(file)

        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("analytics.json").path))
        #expect(store.loadAnalytics() == file)
        let settingsAfter = try String(contentsOf: folder.appendingPathComponent("settings.json"), encoding: .utf8)
        #expect(settingsBefore == settingsAfter)
    }

    @Test func fileDeskStoreReadsBrokenAnalyticsAsEmpty() throws {
        let folder = try makeFolder("analytics-desk-broken")
        defer { try? FileManager.default.removeItem(at: folder) }
        try writeDesk(to: folder)
        try Data("битый".utf8).write(to: folder.appendingPathComponent("analytics.json"))

        #expect(FileDeskStore(directory: folder).loadAnalytics() == .empty)
    }
}
