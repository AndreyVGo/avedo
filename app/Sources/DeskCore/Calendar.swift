import Foundation

public struct DeskCalendar: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct DeskEvent: Equatable, Identifiable, Sendable {
    public var id: String
    public var calendarID: String
    public var calendarTitle: String
    public var title: String
    public var starts: Date
    public var ends: Date
    public var allDay: Bool

    public init(
        id: String,
        calendarID: String,
        calendarTitle: String,
        title: String,
        starts: Date,
        ends: Date,
        allDay: Bool
    ) {
        self.id = id
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.title = title
        self.starts = starts
        self.ends = ends
        self.allDay = allDay
    }

    public static func rowID(identifier: String, starts: Date) -> String {
        "\(identifier)\t\(Int(starts.timeIntervalSince1970.rounded()))"
    }
}

public struct CalendarDay: Equatable, Sendable {
    public var day: Date
    public var calendars: [DeskCalendar]
    public var events: [DeskEvent]

    public init(day: Date, calendars: [DeskCalendar], events: [DeskEvent]) {
        self.day = day
        self.calendars = calendars
        self.events = events
    }
}

public enum CalendarLink: Equatable, Sendable {
    case notConnected
    case connected(CalendarDay)
}

public struct CalendarScreenRequest: Equatable, Sendable {
    public var eventID: String
    public var url: URL

    public init(eventID: String, url: URL) {
        self.eventID = eventID
        self.url = url
    }
}

public enum CalendarSystemScreen {
    public static func url(identifier: String, starts: Date) -> URL? {
        guard !identifier.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "ical"
        components.host = "ekevent"
        components.path = "/\(stamp(starts))/\(identifier)"
        components.queryItems = [
            URLQueryItem(name: "method", value: "show"),
            URLQueryItem(name: "options", value: "more"),
        ]
        return components.url
    }

    public static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }
}

public struct CalendarDayCache: Sendable {
    public struct Entry: Equatable, Sendable {
        public var picture: CalendarDay
        public var storedAt: Date

        public init(picture: CalendarDay, storedAt: Date) {
            self.picture = picture
            self.storedAt = storedAt
        }
    }

    public let ttl: TimeInterval
    private var entries: [Date: Entry] = [:]

    public init(ttl: TimeInterval = 60) {
        self.ttl = ttl
    }

    public mutating func picture(for day: Date, now: Date = Date()) -> CalendarDay? {
        guard let entry = entries[day] else { return nil }
        guard now.timeIntervalSince(entry.storedAt) < ttl else {
            entries.removeValue(forKey: day)
            return nil
        }
        return entry.picture
    }

    public mutating func store(_ picture: CalendarDay, for day: Date, at: Date = Date()) {
        entries[day] = Entry(picture: picture, storedAt: at)
    }

    public mutating func remove(day: Date) {
        entries.removeValue(forKey: day)
    }

    public mutating func invalidate() {
        entries.removeAll()
    }

    public var isEmpty: Bool { entries.isEmpty }
}

@MainActor
public protocol CalendarStoring: AnyObject {
    func load(day: Date, update: @escaping @MainActor (CalendarDay?) -> Void)
    /// Читает несколько дней одним запросом, если хранилище это умеет.
    /// `nil` в ответе означает отказ доступа или отсутствие календаря.
    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor ([Date: CalendarDay]?) -> Void
    )
    func makeEvent(on day: Date) -> CalendarScreenRequest?
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest?
    func remove(eventID: String, on day: Date) -> Bool
}

public extension CalendarStoring {
    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor ([Date: CalendarDay]?) -> Void
    ) {
        _ = requestsAccess
        _ = force
        let calendar = Calendar.current
        let normalized = Array(Set(days.map { calendar.startOfDay(for: $0) })).sorted()
        guard !normalized.isEmpty else {
            update([:])
            return
        }
        var remaining = normalized
        var result: [Date: CalendarDay] = [:]
        func next() {
            guard let day = remaining.first else {
                update(result)
                return
            }
            remaining.removeFirst()
            load(day: day) { picture in
                guard let picture else {
                    update(nil)
                    return
                }
                result[day] = picture
                next()
            }
        }
        next()
    }
}
