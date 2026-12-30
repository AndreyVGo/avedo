import Foundation

public struct DayPlanEntry: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        case task
        case meeting
    }

    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String

    public init(id: String, kind: Kind, title: String, detail: String) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

public struct DayPlan: Equatable, Sendable {
    public var day: Date
    public var isToday: Bool
    public var entries: [DayPlanEntry]

    public init(day: Date, isToday: Bool, entries: [DayPlanEntry]) {
        self.day = day
        self.isToday = isToday
        self.entries = entries
    }

    public var tasks: [DayPlanEntry] {
        entries.filter { $0.kind != .meeting }
    }

    public var meetings: [DayPlanEntry] {
        entries.filter { $0.kind == .meeting }
    }

    public var isEmpty: Bool { entries.isEmpty }
}
