import Foundation

public struct AvedoCalendar: Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct AvedoEvent: Equatable, Identifiable, Sendable {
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
    public var calendars: [AvedoCalendar]
    public var events: [AvedoEvent]

    public init(day: Date, calendars: [AvedoCalendar], events: [AvedoEvent]) {
        self.day = day
        self.calendars = calendars
        self.events = events
    }
}

/// Недельная полоса раздела «Календарь»: семь дней с понедельника по воскресенье.
public enum CalendarWeek {
    /// Дни недели, в которую входит `date`, начиная с понедельника.
    public static func days(containing date: Date, calendar: Calendar = .current) -> [Date] {
        var calendar = calendar
        calendar.firstWeekday = 2
        let start = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: start)
        let offset = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -offset, to: start) ?? start
        return (0 ..< 7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    /// Суббота или воскресенье по принятому в календаре счёту дней недели.
    public static func isWeekend(_ date: Date, calendar: Calendar = .current) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        return weekday == 1 || weekday == 7
    }
}

public enum CalendarLink: Equatable, Sendable {
    case notConnected
    case connected(CalendarDay)
}

/// Причина, по которой раздел «Календарь» не показывает события.
/// В отличие от `CalendarLink.notConnected` причина показывается владельцу дословно.
/// Подключённое состояние выражается `CalendarStatus.connected` и `CalendarLink.connected`.
public enum CalendarIssue: Equatable, Sendable {
    /// Полного доступа к календарю нет: пользователь или система запретили чтение (TCC).
    case denied
    /// Разрешение ещё не запрашивалось; его выдаст системный диалог по «Подключить календарь».
    case notDetermined
    /// Доступ есть, но в «Календаре» нет ни одного календаря.
    case noCalendars
    /// Прочий сбой: текст для владельца.
    case failed(String)

    public var title: String {
        switch self {
        case .denied: deskLocalized("Нет доступа к «Календарю»")
        case .notDetermined: deskLocalized("Календарь не подключён")
        case .noCalendars: deskLocalized("В Календаре нет календарей")
        case .failed: deskLocalized("Не удалось прочитать календарь")
        }
    }

    public var message: String {
        switch self {
        case .denied:
            return deskLocalized("Разрешите Avedo читать «Календарь»: Системные настройки → Конфиденциальность и безопасность → Календарь → Avedo.")
        case .notDetermined:
            return deskLocalized("Нажмите «Подключить календарь» и подтвердите запрос macOS на доступ к «Календарю».")
        case .noCalendars:
            return deskLocalized("Добавьте календарь в macOS или подключите аккаунт в «Интернет-аккаунтах» — события появятся здесь.")
        case .failed(let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
                ? deskLocalized("Повторите проверку. Если ошибка повторяется, проверьте доступ к «Календарю» в системных настройках.")
                : trimmed
        }
    }

    /// Нужно ли предлагать кнопку «Открыть настройки доступа».
    public var needsAccessSettings: Bool {
        switch self {
        case .denied: true
        case .notDetermined, .noCalendars, .failed: false
        }
    }

    /// Относится ли причина к подключению (а не к пустому «Календарю»).
    public var isConnectionFailure: Bool {
        switch self {
        case .noCalendars: false
        case .denied, .notDetermined, .failed: true
        }
    }
}

/// Результат чтения календаря: либо снимки дней, либо причина, почему их нет.
public enum CalendarLoadResult: Equatable, Sendable {
    case days([Date: CalendarDay])
    case failure(CalendarIssue)

    public var pictures: [Date: CalendarDay]? {
        if case .days(let pictures) = self { return pictures }
        return nil
    }

    public var issue: CalendarIssue? {
        if case .failure(let issue) = self { return issue }
        return nil
    }
}

/// Состояние подключения календаря для раздела «Настройки» → «Интеграции».
public struct CalendarStatus: Equatable, Sendable {
    public var connected: Bool
    public var issue: CalendarIssue?
    public var calendars: Int
    public var events: Int
    public var lastLoaded: Date?
    public var checking: Bool

    public init(
        connected: Bool = false,
        issue: CalendarIssue? = nil,
        calendars: Int = 0,
        events: Int = 0,
        lastLoaded: Date? = nil,
        checking: Bool = false
    ) {
        self.connected = connected
        self.issue = issue
        self.calendars = calendars
        self.events = events
        self.lastLoaded = lastLoaded
        self.checking = checking
    }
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
    /// Читает несколько дней одним запросом.
    /// Ответ несёт либо снимки дней, либо причину, по которой их нет:
    /// отказ доступа, незапрошенное разрешение, отсутствие календарей или сбой чтения.
    func load(
        days: [Date],
        requestsAccess: Bool,
        force: Bool,
        update: @escaping @MainActor (CalendarLoadResult) -> Void
    )
    func makeEvent(on day: Date) -> CalendarScreenRequest?
    func screen(for eventID: String, on day: Date) -> CalendarScreenRequest?
    func remove(eventID: String, on day: Date) -> Bool
}

public extension CalendarStoring {
    /// Один день: удобная обёртка над чтением диапазона.
    func load(day: Date, update: @escaping @MainActor (CalendarLoadResult) -> Void) {
        load(days: [day], requestsAccess: true, force: false, update: update)
    }
}
