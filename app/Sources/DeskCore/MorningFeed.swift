import Foundation

public enum LocalDay {
    public static func key(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func yesterday(of date: Date, calendar: Calendar) -> String {
        let previous = calendar.date(byAdding: .day, value: -1, to: date) ?? date
        return key(previous, calendar: calendar)
    }
}

public struct MorningChannel: Equatable, Sendable {
    public var connected: Bool
    public var titles: [String]
    public var missingFigure: Bool
    public var emptyText: String

    public init(connected: Bool, titles: [String] = [], missingFigure: Bool = false, emptyText: String) {
        self.connected = connected
        self.titles = titles
        self.missingFigure = missingFigure
        self.emptyText = emptyText
    }

    public static func disconnected(emptyText: String) -> MorningChannel {
        MorningChannel(connected: false, emptyText: emptyText)
    }
}

public struct MorningSources: Equatable, Sendable {
    public var mail: MorningChannel
    public var meetings: MorningChannel
    public var budgets: MorningChannel
    public var unpaid: MorningChannel
    public var unissued: MorningChannel
    public var otherTitles: [String]
    public var otherConnected: Bool

    public init(
        mail: MorningChannel,
        meetings: MorningChannel,
        budgets: MorningChannel,
        unpaid: MorningChannel,
        unissued: MorningChannel,
        otherTitles: [String] = [],
        otherConnected: Bool = false
    ) {
        self.mail = mail
        self.meetings = meetings
        self.budgets = budgets
        self.unpaid = unpaid
        self.unissued = unissued
        self.otherTitles = otherTitles
        self.otherConnected = otherConnected
    }

    public static let disconnected = MorningSources(
        mail: .disconnected(emptyText: "на сегодня нет"),
        meetings: .disconnected(emptyText: "на сегодня нет"),
        budgets: .disconnected(emptyText: "на сегодня нет"),
        unpaid: .disconnected(emptyText: "на сегодня нет"),
        unissued: .disconnected(emptyText: "на сегодня нет")
    )

    public var connectsExternal: Bool {
        mail.connected || meetings.connected || budgets.connected || unpaid.connected || unissued.connected || otherConnected
    }
}

public enum MorningBlockState: Equatable, Sendable {
    case disconnected
    case notCalculated
    case empty(String)
    case facts([String])
}

public struct MorningBlock: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var state: MorningBlockState

    public var statusText: String? {
        switch state {
        case .disconnected:
            deskLocalized("источник не подключён")
        case .notCalculated:
            deskLocalized("не рассчитано")
        case .empty(let text):
            text
        case .facts:
            nil
        }
    }

    public var titles: [String] {
        if case .facts(let titles) = state { return titles }
        return []
    }
}

public enum MorningFeed {
    public static func blocks(
        cards: [WorkCard],
        now: Date,
        calendar: Calendar,
        sources: MorningSources = .disconnected,
        ratesHours: String = "",
        ratesClient: String = ""
    ) -> [MorningBlock] {
        _ = ratesHours
        _ = ratesClient
        let yesterday = LocalDay.yesterday(of: now, calendar: calendar)
        let closed = cards
            .filter { $0.column == .done && $0.closed == yesterday }
            .map(\.title)
        let priority = cards
            .filter { $0.column == .back || $0.quadrant == 1 }
            .map(\.title)
        var blocks = [
            block("closed", "закрыто вчера", closed.isEmpty ? .empty("за вчера пусто") : .facts(closed)),
            channel("mail", "письма к ответу", sources.mail),
            channel("meetings", "встречи на сегодня", sources.meetings),
            block("priority", "приоритет на сегодня", priority.isEmpty ? .empty("на сегодня нет") : .facts(priority)),
            channel("budgets", "бюджеты за отчётный период", sources.budgets),
            channel("unpaid", "счета не оплачены", sources.unpaid),
            channel("unissued", "счета не выставлены", sources.unissued),
        ]
        if sources.otherConnected {
            for (index, title) in sources.otherTitles.enumerated() where !title.isEmpty {
                blocks.append(block("other-\(index)", title, .facts([title])))
            }
        }
        return blocks
    }

    private static func channel(_ id: String, _ title: String, _ channel: MorningChannel) -> MorningBlock {
        let state: MorningBlockState
        if !channel.connected {
            state = .disconnected
        } else if channel.missingFigure {
            state = .notCalculated
        } else if channel.titles.isEmpty {
            state = .empty(channel.emptyText)
        } else {
            state = .facts(channel.titles)
        }
        return block(id, title, state)
    }

    private static func block(_ id: String, _ title: String, _ state: MorningBlockState) -> MorningBlock {
        MorningBlock(id: id, title: title, state: state)
    }
}
