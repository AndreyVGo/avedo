import Testing
@testable import Avedo

/// Лист «Виджет» открывается только при смене идентичности цели.
/// Постоянный id (`widgetID ?? "new"`) SwiftUI считает той же презентацией,
/// поэтому каждое открытие получает свой токен `openID`.
struct AnalyticsWidgetPickerTargetTests {
    @Test func everyNewWidgetOpeningGetsItsOwnIdentity() {
        let first = AnalyticsWidgetPickerTarget(dashboardID: "dashboard-1", widgetID: nil, current: nil)
        let second = AnalyticsWidgetPickerTarget(dashboardID: "dashboard-1", widgetID: nil, current: nil)
        let third = AnalyticsWidgetPickerTarget(dashboardID: "dashboard-1", widgetID: nil, current: nil)

        #expect(first.id != second.id)
        #expect(second.id != third.id)
        #expect(first.id != third.id)
        #expect(Set([first.id, second.id, third.id]).count == 3)
    }

    @Test func repeatingTheSameEditGetsANewIdentity() {
        let first = AnalyticsWidgetPickerTarget(
            dashboardID: "dashboard-1",
            widgetID: "widget-1",
            current: .report("report-1")
        )
        let second = AnalyticsWidgetPickerTarget(
            dashboardID: "dashboard-1",
            widgetID: "widget-1",
            current: .report("report-1")
        )

        #expect(first.id != second.id)
    }

    @Test func targetKeepsDashboardWidgetAndCurrentSource() {
        let target = AnalyticsWidgetPickerTarget(
            dashboardID: "dashboard-1",
            widgetID: "widget-1",
            current: .report("report-1")
        )
        let adding = AnalyticsWidgetPickerTarget(
            dashboardID: "dashboard-1",
            widgetID: nil,
            current: nil
        )

        #expect(target.dashboardID == "dashboard-1")
        #expect(target.widgetID == "widget-1")
        #expect(target.current == .report("report-1"))
        #expect(adding.dashboardID == "dashboard-1")
        #expect(adding.widgetID == nil)
        #expect(adding.current == nil)
    }
}
