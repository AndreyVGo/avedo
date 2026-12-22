import Foundation
import Testing
@testable import DeskCore

private func utcCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
    return calendar
}

private func utcDate(year: Int, month: Int, day: Int) -> Date {
    let calendar = utcCalendar()
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
}

private func card(_ title: String, column: WorkColumn, quadrant: Int, closed: String? = nil) -> WorkCard {
    WorkCard(id: title, title: title, column: column, quadrant: quadrant, closed: closed)
}

@MainActor
struct MorningFeedTests {
    @Test func yesterdayKeepsOnlyThePreviousLocalDay() {
        let calendar = utcCalendar()
        let now = utcDate(year: 2026, month: 12, day: 4)
        let cards = [
            card("Вчерашняя", column: .done, quadrant: 2, closed: "2026-12-03"),
            card("Сегодняшняя", column: .done, quadrant: 2, closed: "2026-12-04"),
            card("Без даты", column: .done, quadrant: 2),
            card("Не закрыта", column: .work, quadrant: 2, closed: "2026-12-03"),
        ]
        let blocks = MorningFeed.blocks(cards: cards, now: now, calendar: calendar)
        let closed = blocks.first { $0.id == "closed" }
        #expect(closed?.titles == ["Вчерашняя"])
        #expect(blocks.map(\.title) == [
            "закрыто вчера",
            "письма к ответу",
            "встречи на сегодня",
            "приоритет на сегодня",
            "бюджеты за отчётный период",
            "счета не оплачены",
            "счета не выставлены",
        ])
    }

    @Test func emptyConnectedSourceDiffersFromDisconnected() {
        var sources = MorningSources.disconnected
        sources.meetings.connected = true
        let blocks = MorningFeed.blocks(
            cards: [],
            now: utcDate(year: 2026, month: 12, day: 4),
            calendar: utcCalendar(),
            sources: sources
        )
        #expect(blocks.first { $0.id == "meetings" }?.statusText == "на сегодня нет")
        #expect(blocks.first { $0.id == "mail" }?.statusText == "источник не подключён")
        #expect(blocks.first { $0.id == "closed" }?.statusText == "за вчера пусто")
    }

    @Test func missingFigureStaysUncalculatedAndRatesStayOut() {
        var sources = MorningSources.disconnected
        sources.budgets.connected = true
        sources.budgets.missingFigure = true
        sources.budgets.titles = ["100"]
        let blocks = MorningFeed.blocks(
            cards: [card("Re: ответ", column: .new, quadrant: 3)],
            now: utcDate(year: 2026, month: 12, day: 4),
            calendar: utcCalendar(),
            sources: sources,
            ratesHours: "8",
            ratesClient: "5000"
        )
        let budgets = blocks.first { $0.id == "budgets" }
        #expect(budgets?.statusText == "не рассчитано")
        #expect(budgets?.titles.isEmpty == true)
        #expect(blocks.first { $0.id == "mail" }?.titles.isEmpty == true)
        let figures = ["8", "5000", "100"]
        let shown = blocks.flatMap { [$0.title, $0.statusText ?? ""] + $0.titles }
        #expect(shown.allSatisfy { line in figures.allSatisfy { !line.contains($0) } })
    }

    @Test func priorityKeepsReturnedAndFirstQuadrantOrder() {
        let cards = [
            card("Вернулась", column: .back, quadrant: 2),
            card("Обычная", column: .new, quadrant: 2),
            card("Первая", column: .new, quadrant: 1),
            card("Обе", column: .back, quadrant: 1),
        ]
        let blocks = MorningFeed.blocks(
            cards: cards,
            now: utcDate(year: 2026, month: 12, day: 4),
            calendar: utcCalendar()
        )
        #expect(blocks.first { $0.id == "priority" }?.titles == ["Вернулась", "Первая", "Обе"])
    }

    @Test func extraFactAppearsOnlyFromAConnectedSource() {
        var sources = MorningSources.disconnected
        sources.otherConnected = true
        sources.otherTitles = ["Освоенный бюджет"]
        let blocks = MorningFeed.blocks(
            cards: [],
            now: utcDate(year: 2026, month: 12, day: 4),
            calendar: utcCalendar(),
            sources: sources
        )
        #expect(blocks.count == 8)
        #expect(blocks.last?.titles == ["Освоенный бюджет"])
    }

    @Test func openingWithoutAConnectedSourceCallsNobody() {
        let model = DeskModel(snapshot: .empty, store: nil)
        var calls = 0
        model.morningSourceReader = {
            calls += 1
            return .disconnected
        }
        model.openMorning(now: utcDate(year: 2026, month: 12, day: 4), calendar: utcCalendar())
        model.openMorning(now: utcDate(year: 2026, month: 12, day: 4), calendar: utcCalendar())
        model.refreshMorning(now: utcDate(year: 2026, month: 12, day: 4), calendar: utcCalendar())
        #expect(calls == 0)
        #expect(model.morningExternalReads == 0)
    }

    @Test func connectedSourceIsReadOncePerDayAndAgainOnRefresh() {
        let model = DeskModel(snapshot: .empty, store: nil)
        var sources = MorningSources.disconnected
        sources.meetings.connected = true
        model.morningSources = sources
        var calls = 0
        model.morningSourceReader = {
            calls += 1
            return sources
        }
        let now = utcDate(year: 2026, month: 12, day: 4)
        let calendar = utcCalendar()
        model.openMorning(now: now, calendar: calendar)
        model.openMorning(now: now, calendar: calendar)
        #expect(calls == 1)
        model.refreshMorning(now: now, calendar: calendar)
        #expect(calls == 2)
        #expect(model.morningExternalReads == 2)
    }

    @Test func closingStampsTheLocalDayAndLeavingClearsIt() {
        var snapshot = DeskSnapshot.empty
        snapshot.cards = [
            WorkCard(id: "T-158", title: "Карточка", column: .new, quadrant: 1),
        ]
        let model = DeskModel(snapshot: snapshot, store: nil)
        model.move("T-158", to: .done)
        let closed = model.card("T-158")?.closed
        #expect(closed?.count == 10)
        #expect(closed?.allSatisfy { $0.isNumber || $0 == "-" } == true)
        model.move("T-158", to: .work)
        #expect(model.card("T-158")?.closed == nil)
        #expect(model.card("T-158")?.column == .work)
    }
}
