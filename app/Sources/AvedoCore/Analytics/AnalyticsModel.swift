import Foundation

// MARK: - Типы полей

/// Тип поля каталога. Тип задаёт допустимые операторы, агрегации и формат.
public enum AnalyticsFieldType: String, Codable, CaseIterable, Sendable {
    case text
    case number
    case money
    case date
    case bool
    case choice
    case reference
    case multiReference

    public var isNumeric: Bool {
        self == .number || self == .money
    }

    /// Операторы условия для типа. Порядок — порядок в редакторе отчёта.
    public var operators: [AnalyticsOperator] {
        switch self {
        case .text:
            [.equals, .notEquals, .contains, .notContains, .isEmpty, .isNotEmpty]
        case .number, .money:
            [.equals, .notEquals, .greaterThan, .greaterOrEqual, .lessThan, .lessOrEqual, .between, .isEmpty, .isNotEmpty]
        case .date:
            [.onDay, .before, .after, .between, .thisDay, .thisWeek, .thisMonth, .thisQuarter, .thisYear, .isEmpty, .isNotEmpty]
        case .bool:
            [.isTrue, .isFalse]
        case .choice, .reference:
            [.equals, .notEquals, .inList, .notInList, .isEmpty, .isNotEmpty]
        case .multiReference:
            [.contains, .notContains, .isEmpty, .isNotEmpty]
        }
    }

    /// Агрегации для типа. `share` считается только в группировке.
    public var measures: [AnalyticsMeasure] {
        switch self {
        case .text, .date:
            [.count, .distinct]
        case .number, .money:
            [.count, .distinct, .sum, .average, .min, .max]
        case .bool:
            [.count, .share]
        case .choice, .reference, .multiReference:
            [.count, .distinct, .share]
        }
    }

    /// Формат значения по умолчанию для UI.
    public var defaultFormat: AnalyticsFieldFormat {
        switch self {
        case .text: .plain
        case .number: .number
        case .money: .money
        case .date: .date
        case .bool: .boolean
        case .choice: .choice
        case .reference: .entity
        case .multiReference: .list
        }
    }
}

public enum AnalyticsFieldFormat: String, Codable, CaseIterable, Sendable {
    case plain
    case number
    case money
    case date
    case boolean
    case choice
    case entity
    case list
    case bytes
}

public enum AnalyticsMeasure: String, Codable, CaseIterable, Sendable {
    case count
    case distinct
    case sum
    case average = "avg"
    case min
    case max
    case share
}

public enum AnalyticsOperator: String, Codable, CaseIterable, Sendable {
    case equals
    case notEquals
    case contains
    case notContains
    case isEmpty
    case isNotEmpty
    case greaterThan
    case greaterOrEqual
    case lessThan
    case lessOrEqual
    case between
    case inList
    case notInList
    case isTrue
    case isFalse
    case onDay
    case before
    case after
    case thisDay
    case thisWeek
    case thisMonth
    case thisQuarter
    case thisYear

    /// Нужно ли значение условия.
    public var needsValue: Bool {
        switch self {
        case .isEmpty, .isNotEmpty, .isTrue, .isFalse,
             .thisDay, .thisWeek, .thisMonth, .thisQuarter, .thisYear:
            false
        default:
            true
        }
    }

    /// Нужно ли два значения (границы).
    public var needsTwoValues: Bool {
        self == .between
    }
}

public enum AnalyticsCombinator: String, Codable, CaseIterable, Sendable {
    case and
    case or
}

public enum AnalyticsSortDirection: String, Codable, CaseIterable, Sendable {
    case ascending
    case descending
}

public enum AnalyticsDateGranularity: String, Codable, CaseIterable, Sendable {
    case day
    case week
    case month
    case quarter
    case year
}

public enum AnalyticsGroupSort: String, Codable, CaseIterable, Sendable {
    case label
    case value
}

// MARK: - Ссылки и даты

/// Ссылка на сущность или вариант выбора: `id` для сравнения, `title` для показа.
public struct AnalyticsReference: Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var title: String

    public init(id: String, title: String = "") {
        self.id = id
        self.title = title
    }

    public var display: String {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedTitle.isEmpty { return trimmedTitle }
        return id.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var key: String {
        AnalyticsNormalize.text(id)
    }

    /// Ключи для сравнения в условиях: и `id`, и `title`.
    public var matchKeys: Set<String> {
        var keys: Set<String> = []
        let normalizedID = AnalyticsNormalize.text(id)
        if !normalizedID.isEmpty { keys.insert(normalizedID) }
        let normalizedTitle = AnalyticsNormalize.text(title)
        if !normalizedTitle.isEmpty { keys.insert(normalizedTitle) }
        return keys
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
    }
}

/// День без времени. Хранится строкой `ГГГГ-ММ-ДД`, сравнение — по календарю.
public struct AnalyticsDate: Equatable, Hashable, Comparable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int

    private static let validationCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    public init?(year: Int, month: Int, day: Int) {
        guard (1 ... 9999).contains(year), (1 ... 12).contains(month), (1 ... 31).contains(day) else {
            return nil
        }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.calendar = Self.validationCalendar
        guard let date = components.date else { return nil }
        let back = Self.validationCalendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == year, back.month == month, back.day == day else { return nil }
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(iso: String) {
        let text = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else {
            return nil
        }
        self.init(year: year, month: month, day: day)
    }

    public init(date: Date, calendar: Calendar) {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        if let year = components.year, let month = components.month, let day = components.day,
           let valid = AnalyticsDate(year: year, month: month, day: day) {
            self = valid
        } else {
            self.year = 1970
            self.month = 1
            self.day = 1
        }
    }

    public var iso: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public var display: String {
        String(format: "%02d.%02d.%04d", day, month, year)
    }

    public static func < (lhs: AnalyticsDate, rhs: AnalyticsDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    /// Начало дня в календаре пользователя; `nil`, если дата не собралась.
    public func startDate(in calendar: Calendar) -> Date? {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        return calendar.date(from: components)
    }
}

extension AnalyticsDate: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let date = AnalyticsDate(iso: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Дата должна быть в формате ГГГГ-ММ-ДД"
            )
        }
        self = date
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(iso)
    }
}

/// Граница периода для группировки по дате.
public struct AnalyticsDateBucket: Equatable, Hashable, Sendable {
    public var granularity: AnalyticsDateGranularity
    public var start: AnalyticsDate
    public var key: String
    public var title: String

    public init(granularity: AnalyticsDateGranularity, start: AnalyticsDate, key: String, title: String) {
        self.granularity = granularity
        self.start = start
        self.key = key
        self.title = title
    }

    public static func make(
        for date: AnalyticsDate,
        granularity: AnalyticsDateGranularity,
        calendar: Calendar
    ) -> AnalyticsDateBucket {
        let start: AnalyticsDate
        switch granularity {
        case .day:
            start = date
        case .week:
            start = startOfWeek(for: date, calendar: calendar) ?? date
        case .month:
            start = AnalyticsDate(year: date.year, month: date.month, day: 1) ?? date
        case .quarter:
            let month = ((date.month - 1) / 3) * 3 + 1
            start = AnalyticsDate(year: date.year, month: month, day: 1) ?? date
        case .year:
            start = AnalyticsDate(year: date.year, month: 1, day: 1) ?? date
        }

        switch granularity {
        case .day, .week:
            return AnalyticsDateBucket(
                granularity: granularity,
                start: start,
                key: start.iso,
                title: start.display
            )
        case .month:
            let key = String(format: "%04d-%02d", start.year, start.month)
            return AnalyticsDateBucket(
                granularity: .month,
                start: start,
                key: key,
                title: String(format: "%02d.%04d", start.month, start.year)
            )
        case .quarter:
            let quarter = (start.month - 1) / 3 + 1
            let key = String(format: "%04d-Q%d", start.year, quarter)
            return AnalyticsDateBucket(
                granularity: .quarter,
                start: start,
                key: key,
                title: key
            )
        case .year:
            let key = String(format: "%04d", start.year)
            return AnalyticsDateBucket(
                granularity: .year,
                start: start,
                key: key,
                title: key
            )
        }
    }

    private static func startOfWeek(for date: AnalyticsDate, calendar: Calendar) -> AnalyticsDate? {
        guard let raw = date.startDate(in: calendar) else { return nil }
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: raw) else { return nil }
        return AnalyticsDate(date: interval.start, calendar: calendar)
    }
}

// MARK: - Значение

/// Значение поля факта или условия. Пустое значение — `.none`.
public enum AnalyticsValue: Equatable, Sendable {
    case none
    case text(String)
    case number(Double)
    case date(AnalyticsDate)
    case bool(Bool)
    case reference(AnalyticsReference)
    case multiReference([AnalyticsReference])

    public static func reference(id: String, title: String = "") -> AnalyticsValue {
        .reference(AnalyticsReference(id: id, title: title))
    }

    public var isEmpty: Bool {
        switch self {
        case .none:
            true
        case .text(let text):
            text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .number, .date, .bool:
            false
        case .reference(let reference):
            reference.key.isEmpty
        case .multiReference(let references):
            references.allSatisfy { $0.key.isEmpty }
        }
    }

    public var textValue: String? {
        switch self {
        case .text(let text):
            text
        case .reference(let reference):
            reference.display
        case .multiReference(let references):
            references.map(\.display).joined(separator: ", ")
        default:
            nil
        }
    }

    public var numberValue: Double? {
        switch self {
        case .number(let number):
            number
        default:
            nil
        }
    }

    public var dateValue: AnalyticsDate? {
        switch self {
        case .date(let date):
            date
        default:
            nil
        }
    }

    public var booleanValue: Bool? {
        switch self {
        case .bool(let flag):
            flag
        default:
            nil
        }
    }

    public var referenceValue: AnalyticsReference? {
        switch self {
        case .reference(let reference):
            reference
        default:
            nil
        }
    }

    public var referenceValues: [AnalyticsReference] {
        switch self {
        case .reference(let reference):
            [reference]
        case .multiReference(let references):
            references
        default:
            []
        }
    }

    /// Показ значения без форматирования колонки.
    public var displayText: String {
        switch self {
        case .none:
            ""
        case .text(let text):
            text
        case .number(let number):
            AnalyticsNormalize.number(number)
        case .date(let date):
            date.display
        case .bool(let flag):
            flag ? deskLocalized("Да") : deskLocalized("Нет")
        case .reference(let reference):
            reference.display
        case .multiReference(let references):
            references.map(\.display).joined(separator: ", ")
        }
    }

    /// Ключ для группировки и подсчёта уникальных значений.
    public var identityKey: String {
        switch self {
        case .none:
            ""
        case .text(let text):
            AnalyticsNormalize.text(text)
        case .number(let number):
            AnalyticsNormalize.number(number)
        case .date(let date):
            date.iso
        case .bool(let flag):
            flag ? "true" : "false"
        case .reference(let reference):
            reference.key
        case .multiReference(let references):
            references.map(\.key).filter { !$0.isEmpty }.sorted().joined(separator: "|")
        }
    }

    /// Ключи для сравнения с условием: у ссылок это и id, и подпись.
    public var matchKeys: Set<String> {
        switch self {
        case .none:
            []
        case .text(let text):
            [AnalyticsNormalize.text(text)]
        case .number(let number):
            [AnalyticsNormalize.number(number)]
        case .date(let date):
            [date.iso]
        case .bool(let flag):
            [flag ? "true" : "false"]
        case .reference(let reference):
            reference.matchKeys
        case .multiReference(let references):
            references.reduce(into: Set<String>()) { result, reference in
                result.formUnion(reference.matchKeys)
            }
        }
    }
}

extension AnalyticsValue: Codable {
    private enum Kind: String, Codable {
        case none
        case text
        case number
        case date
        case bool
        case reference
        case multiReference
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case text
        case number
        case date
        case bool
        case reference
        case references
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .type) {
        case .none:
            self = .none
        case .text:
            self = .text(try container.decode(String.self, forKey: .text))
        case .number:
            self = .number(try container.decode(Double.self, forKey: .number))
        case .date:
            self = .date(try container.decode(AnalyticsDate.self, forKey: .date))
        case .bool:
            self = .bool(try container.decode(Bool.self, forKey: .bool))
        case .reference:
            self = .reference(try container.decode(AnalyticsReference.self, forKey: .reference))
        case .multiReference:
            self = .multiReference(try container.decode([AnalyticsReference].self, forKey: .references))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .none:
            try container.encode(Kind.none, forKey: .type)
        case .text(let text):
            try container.encode(Kind.text, forKey: .type)
            try container.encode(text, forKey: .text)
        case .number(let number):
            try container.encode(Kind.number, forKey: .type)
            try container.encode(number, forKey: .number)
        case .date(let date):
            try container.encode(Kind.date, forKey: .type)
            try container.encode(date, forKey: .date)
        case .bool(let flag):
            try container.encode(Kind.bool, forKey: .type)
            try container.encode(flag, forKey: .bool)
        case .reference(let reference):
            try container.encode(Kind.reference, forKey: .type)
            try container.encode(reference, forKey: .reference)
        case .multiReference(let references):
            try container.encode(Kind.multiReference, forKey: .type)
            try container.encode(references, forKey: .references)
        }
    }
}

// MARK: - Фильтры

public struct AnalyticsCondition: Codable, Equatable, Sendable {
    public var field: String
    public var op: AnalyticsOperator
    public var values: [AnalyticsValue]

    public init(field: String, op: AnalyticsOperator, values: [AnalyticsValue] = []) {
        self.field = field
        self.op = op
        self.values = values
    }

    public init(field: String, op: AnalyticsOperator, value: AnalyticsValue) {
        self.init(field: field, op: op, values: [value])
    }

    private enum CodingKeys: String, CodingKey {
        case field
        case op
        case values
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        field = try container.decode(String.self, forKey: .field)
        op = try container.decode(AnalyticsOperator.self, forKey: .op)
        values = try container.decodeIfPresent([AnalyticsValue].self, forKey: .values) ?? []
    }
}

/// Группа условий `И`/`ИЛИ` с вложенными группами.
/// Пустая группа пропускает все записи.
public struct AnalyticsFilterGroup: Codable, Equatable, Sendable {
    public var combinator: AnalyticsCombinator
    public var conditions: [AnalyticsCondition]
    public var groups: [AnalyticsFilterGroup]

    public init(
        combinator: AnalyticsCombinator = .and,
        conditions: [AnalyticsCondition] = [],
        groups: [AnalyticsFilterGroup] = []
    ) {
        self.combinator = combinator
        self.conditions = conditions
        self.groups = groups
    }

    public static var all: AnalyticsFilterGroup {
        AnalyticsFilterGroup()
    }

    public static func and(
        _ conditions: [AnalyticsCondition] = [],
        groups: [AnalyticsFilterGroup] = []
    ) -> AnalyticsFilterGroup {
        AnalyticsFilterGroup(combinator: .and, conditions: conditions, groups: groups)
    }

    public static func or(
        _ conditions: [AnalyticsCondition] = [],
        groups: [AnalyticsFilterGroup] = []
    ) -> AnalyticsFilterGroup {
        AnalyticsFilterGroup(combinator: .or, conditions: conditions, groups: groups)
    }

    public var isEmpty: Bool {
        conditions.isEmpty && groups.isEmpty
    }

    private enum CodingKeys: String, CodingKey {
        case combinator
        case conditions
        case groups
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        combinator = try container.decodeIfPresent(AnalyticsCombinator.self, forKey: .combinator) ?? .and
        conditions = try container.decodeIfPresent([AnalyticsCondition].self, forKey: .conditions) ?? []
        groups = try container.decodeIfPresent([AnalyticsFilterGroup].self, forKey: .groups) ?? []
    }
}

public struct AnalyticsSort: Codable, Equatable, Sendable {
    public var field: String
    public var direction: AnalyticsSortDirection

    public init(field: String, direction: AnalyticsSortDirection = .ascending) {
        self.field = field
        self.direction = direction
    }

    private enum CodingKeys: String, CodingKey {
        case field
        case direction
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        field = try container.decode(String.self, forKey: .field)
        direction = try container.decodeIfPresent(AnalyticsSortDirection.self, forKey: .direction) ?? .ascending
    }
}

// MARK: - Запас на будущее

/// Произвольное значение JSON. Хранит ключи, которых нет в текущей модели,
/// чтобы сохранение конфигурации не теряло данные будущих версий.
public enum AnalyticsJSON: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([AnalyticsJSON])
    case object([String: AnalyticsJSON])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let flag = try? container.decode(Bool.self) {
            self = .bool(flag)
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let text = try? container.decode(String.self) {
            self = .string(text)
        } else if let items = try? container.decode([AnalyticsJSON].self) {
            self = .array(items)
        } else if let members = try? container.decode([String: AnalyticsJSON].self) {
            self = .object(members)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Неизвестное значение JSON"
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .bool(let flag):
            try container.encode(flag)
        case .number(let number):
            try container.encode(number)
        case .string(let text):
            try container.encode(text)
        case .array(let items):
            try container.encode(items)
        case .object(let members):
            try container.encode(members)
        }
    }
}

struct AnalyticsAnyCodingKey: CodingKey {
    var stringValue: String

    init(_ string: String) {
        stringValue = string
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
    }

    var intValue: Int? { nil }

    init?(intValue: Int) { nil }
}

// MARK: - Отчёт

/// Сохранённый отчёт: источник, условия, колонки, сортировка.
/// Значения не хранит — только ссылки на поля каталога.
public struct AnalyticsReport: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var source: String
    public var filter: AnalyticsFilterGroup
    public var columns: [String]
    public var sort: [AnalyticsSort]
    /// Время последнего изменения в секундах от 1970 года; `nil` — не известно.
    public var modified: Double?
    /// Ключи, которые текущая модель не знает. Сохраняются без изменений.
    public var extras: [String: AnalyticsJSON]

    public init(
        id: String,
        title: String,
        source: String,
        filter: AnalyticsFilterGroup = .all,
        columns: [String] = [],
        sort: [AnalyticsSort] = [],
        modified: Double? = nil,
        extras: [String: AnalyticsJSON] = [:]
    ) {
        self.id = id
        self.title = title
        self.source = source
        self.filter = filter
        self.columns = columns
        self.sort = sort
        self.modified = modified
        self.extras = extras
    }

    /// Сравнение содержимого без времени изменения: автосохранение не должно
    /// писать отчёт заново из-за одного нового штампа времени.
    public func sameContent(as other: AnalyticsReport) -> Bool {
        guard id == other.id else { return false }
        var lhs = self
        var rhs = other
        lhs.modified = nil
        rhs.modified = nil
        return lhs == rhs
    }

    static let codingKeys: Set<String> = ["id", "title", "source", "filter", "columns", "sort", "modified"]

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case source
        case filter
        case columns
        case sort
        case modified
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        source = try container.decode(String.self, forKey: .source)
        filter = try container.decodeIfPresent(AnalyticsFilterGroup.self, forKey: .filter) ?? .all
        columns = try container.decodeIfPresent([String].self, forKey: .columns) ?? []
        sort = try container.decodeIfPresent([AnalyticsSort].self, forKey: .sort) ?? []
        modified = try container.decodeIfPresent(Double.self, forKey: .modified)

        var extras: [String: AnalyticsJSON] = [:]
        let anyContainer = try decoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        for key in anyContainer.allKeys where !Self.codingKeys.contains(key.stringValue) {
            if let value = try? anyContainer.decode(AnalyticsJSON.self, forKey: key) {
                extras[key.stringValue] = value
            }
        }
        self.extras = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        try container.encode(id, forKey: AnalyticsAnyCodingKey("id"))
        try container.encode(title, forKey: AnalyticsAnyCodingKey("title"))
        try container.encode(source, forKey: AnalyticsAnyCodingKey("source"))
        try container.encode(filter, forKey: AnalyticsAnyCodingKey("filter"))
        try container.encode(columns, forKey: AnalyticsAnyCodingKey("columns"))
        try container.encode(sort, forKey: AnalyticsAnyCodingKey("sort"))
        try container.encodeIfPresent(modified, forKey: AnalyticsAnyCodingKey("modified"))
        for (key, value) in extras where !Self.codingKeys.contains(key) {
            try container.encode(value, forKey: AnalyticsAnyCodingKey(key))
        }
    }
}

// MARK: - Диаграмма

/// Тип диаграммы. `table` — таблица агрегатов по группам.
public enum AnalyticsChartKind: String, Codable, CaseIterable, Sendable {
    case kpi
    case bars
    case column
    case line
    case pie
    case funnel
    case table

    /// Нужна ли диаграмме группировка. KPI и таблица могут считать значение без групп.
    public var needsGroupBy: Bool {
        switch self {
        case .kpi, .table: false
        case .bars, .column, .line, .pie, .funnel: true
        }
    }
}

/// Сортировка групп диаграммы: по значению агрегата или по подписи.
public enum AnalyticsChartSort: String, Codable, CaseIterable, Sendable {
    case value
    case label
}

/// Сохранённая диаграмма: представление над отчётом. Данные не хранит —
/// только ссылку на отчёт и параметры показа.
public struct AnalyticsChart: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    /// id отчёта, на который смотрит диаграмма.
    public var report: String
    public var kind: AnalyticsChartKind
    /// Поле группировки из колонок отчёта; `nil` — без групп (KPI и таблица).
    public var groupBy: String?
    public var measure: AnalyticsMeasure
    /// Поле значения для `distinct`, `sum`, `avg`, `min` и `max`; `nil` — поле группы.
    public var measureField: String?
    public var sort: AnalyticsChartSort
    /// Топ-N групп; остальное сворачивается в «Другое». `nil` — без лимита.
    public var limit: Int?
    /// Ключи, которые текущая модель не знает. Сохраняются без изменений.
    public var extras: [String: AnalyticsJSON]

    /// Ссылка на отчёт в терминах модели: диаграмма хранит только его id.
    public var reportID: String { report }

    public init(
        id: String,
        title: String,
        report: String,
        kind: AnalyticsChartKind = .bars,
        groupBy: String? = nil,
        measure: AnalyticsMeasure = .count,
        measureField: String? = nil,
        sort: AnalyticsChartSort = .value,
        limit: Int? = nil,
        extras: [String: AnalyticsJSON] = [:]
    ) {
        self.id = id
        self.title = title
        self.report = report
        self.kind = kind
        self.groupBy = groupBy
        self.measure = measure
        self.measureField = measureField
        self.sort = sort
        self.limit = limit
        self.extras = extras
    }

    static let codingKeys: Set<String> = [
        "id", "title", "report", "kind", "groupBy", "measure", "measureField", "sort", "limit",
    ]

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case report
        case kind
        case groupBy
        case measure
        case measureField
        case sort
        case limit
    }

    /// Незнакомый тип диаграммы читается как таблица, а неизвестные ключи
    /// сохраняются: файл будущей версии не теряется целиком.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        report = try container.decodeIfPresent(String.self, forKey: .report) ?? ""
        kind = (try? container.decodeIfPresent(AnalyticsChartKind.self, forKey: .kind)) ?? .table
        groupBy = try container.decodeIfPresent(String.self, forKey: .groupBy)
        measure = (try? container.decodeIfPresent(AnalyticsMeasure.self, forKey: .measure)) ?? .count
        measureField = try container.decodeIfPresent(String.self, forKey: .measureField)
        sort = (try? container.decodeIfPresent(AnalyticsChartSort.self, forKey: .sort)) ?? .value
        limit = try container.decodeIfPresent(Int.self, forKey: .limit)

        var extras: [String: AnalyticsJSON] = [:]
        let anyContainer = try decoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        for key in anyContainer.allKeys where !Self.codingKeys.contains(key.stringValue) {
            if let value = try? anyContainer.decode(AnalyticsJSON.self, forKey: key) {
                extras[key.stringValue] = value
            }
        }
        self.extras = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        try container.encode(id, forKey: AnalyticsAnyCodingKey("id"))
        try container.encode(title, forKey: AnalyticsAnyCodingKey("title"))
        try container.encode(report, forKey: AnalyticsAnyCodingKey("report"))
        try container.encode(kind, forKey: AnalyticsAnyCodingKey("kind"))
        try container.encodeIfPresent(groupBy, forKey: AnalyticsAnyCodingKey("groupBy"))
        try container.encode(measure, forKey: AnalyticsAnyCodingKey("measure"))
        try container.encodeIfPresent(measureField, forKey: AnalyticsAnyCodingKey("measureField"))
        try container.encode(sort, forKey: AnalyticsAnyCodingKey("sort"))
        try container.encodeIfPresent(limit, forKey: AnalyticsAnyCodingKey("limit"))
        for (key, value) in extras where !Self.codingKeys.contains(key) {
            try container.encode(value, forKey: AnalyticsAnyCodingKey(key))
        }
    }
}

// MARK: - Файл конфигурации

/// Содержимое `analytics.json`: версия, выбранные отчёт и дашборд,
/// сохранённые отчёты, диаграммы и дашборды.
public struct AnalyticsFile: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var selectedReport: String?
    public var reports: [AnalyticsReport]
    /// Диаграммы — представления над отчётами; данных не хранят.
    public var charts: [AnalyticsChart]
    /// Активный дашборд раздела «Статистика».
    public var selectedDashboard: String?
    /// Дашборды — раскладка виджетов над отчётами и диаграммами.
    public var dashboards: [AnalyticsDashboard]
    /// Ключи, которые текущая модель не знает.
    public var extras: [String: AnalyticsJSON]

    public init(
        version: Int = AnalyticsFile.currentVersion,
        selectedReport: String? = nil,
        reports: [AnalyticsReport] = [],
        charts: [AnalyticsChart] = [],
        selectedDashboard: String? = nil,
        dashboards: [AnalyticsDashboard] = [],
        extras: [String: AnalyticsJSON] = [:]
    ) {
        self.version = version
        self.selectedReport = selectedReport
        self.reports = reports
        self.charts = charts
        self.selectedDashboard = selectedDashboard
        self.dashboards = dashboards
        self.extras = extras
    }

    public static let empty = AnalyticsFile()

    static let codingKeys: Set<String> = [
        "version", "selectedReport", "reports", "charts", "selectedDashboard", "dashboards",
    ]

    private enum CodingKeys: String, CodingKey {
        case version
        case selectedReport
        case reports
        case selectedDashboard
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? Self.currentVersion
        selectedReport = try container.decodeIfPresent(String.self, forKey: .selectedReport)
        reports = try container.decodeIfPresent([AnalyticsReport].self, forKey: .reports) ?? []
        selectedDashboard = try container.decodeIfPresent(String.self, forKey: .selectedDashboard)
        charts = []
        dashboards = []

        var extras: [String: AnalyticsJSON] = [:]
        let anyContainer = try decoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        for key in anyContainer.allKeys where !Self.codingKeys.contains(key.stringValue) {
            if let value = try? anyContainer.decode(AnalyticsJSON.self, forKey: key) {
                extras[key.stringValue] = value
            }
        }
        let chartsKey = AnalyticsAnyCodingKey("charts")
        if anyContainer.contains(chartsKey) {
            if let decoded = try? anyContainer.decode([AnalyticsChart].self, forKey: chartsKey) {
                charts = decoded
            } else if let raw = try? anyContainer.decode(AnalyticsJSON.self, forKey: chartsKey) {
                // Диаграммы незнакомого формата сохраняются как есть.
                extras["charts"] = raw
            }
        }
        let dashboardsKey = AnalyticsAnyCodingKey("dashboards")
        if anyContainer.contains(dashboardsKey) {
            if let decoded = try? anyContainer.decode([AnalyticsDashboard].self, forKey: dashboardsKey) {
                dashboards = decoded
            } else if let raw = try? anyContainer.decode(AnalyticsJSON.self, forKey: dashboardsKey) {
                // Дашборды незнакомого формата сохраняются как есть.
                extras["dashboards"] = raw
            }
        }
        self.extras = extras
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: AnalyticsAnyCodingKey.self)
        try container.encode(version, forKey: AnalyticsAnyCodingKey("version"))
        try container.encodeIfPresent(selectedReport, forKey: AnalyticsAnyCodingKey("selectedReport"))
        try container.encode(reports, forKey: AnalyticsAnyCodingKey("reports"))
        if let raw = extras["charts"] {
            try container.encode(raw, forKey: AnalyticsAnyCodingKey("charts"))
        } else {
            try container.encode(charts, forKey: AnalyticsAnyCodingKey("charts"))
        }
        try container.encodeIfPresent(selectedDashboard, forKey: AnalyticsAnyCodingKey("selectedDashboard"))
        if let raw = extras["dashboards"] {
            try container.encode(raw, forKey: AnalyticsAnyCodingKey("dashboards"))
        } else {
            try container.encode(dashboards, forKey: AnalyticsAnyCodingKey("dashboards"))
        }
        for (key, value) in extras where !Self.codingKeys.contains(key) {
            try container.encode(value, forKey: AnalyticsAnyCodingKey(key))
        }
    }
}

// MARK: - Результат вычисления

public struct AnalyticsColumn: Equatable, Sendable {
    public var field: String
    public var title: String
    public var type: AnalyticsFieldType

    public init(field: String, title: String, type: AnalyticsFieldType) {
        self.field = field
        self.title = title
        self.type = type
    }
}

public struct AnalyticsRow: Equatable, Sendable {
    public var recordID: String
    public var cells: [AnalyticsValue]

    public init(recordID: String, cells: [AnalyticsValue]) {
        self.recordID = recordID
        self.cells = cells
    }

    public func value(at index: Int) -> AnalyticsValue {
        guard cells.indices.contains(index) else { return .none }
        return cells[index]
    }
}

public enum AnalyticsIssue: Equatable, Hashable, Sendable {
    case unknownField(String)
    case unknownSource(String)
    case invalidCondition(String)
}

public struct AnalyticsTable: Equatable, Sendable {
    public var source: String
    public var columns: [AnalyticsColumn]
    public var rows: [AnalyticsRow]
    /// Строк до применения лимита.
    public var totalRows: Int
    public var issues: [AnalyticsIssue]

    public init(
        source: String,
        columns: [AnalyticsColumn],
        rows: [AnalyticsRow],
        totalRows: Int,
        issues: [AnalyticsIssue] = []
    ) {
        self.source = source
        self.columns = columns
        self.rows = rows
        self.totalRows = totalRows
        self.issues = issues
    }

    public var isEmpty: Bool {
        rows.isEmpty
    }
}

public struct AnalyticsGroupResult: Equatable, Sendable {
    public var key: String
    public var label: String
    public var value: AnalyticsValue
    public var count: Int
    public var measure: AnalyticsValue
    public var measureKind: AnalyticsMeasure
    /// Доля записей группы от всех записей выборки, 0...1.
    public var share: Double

    public init(
        key: String,
        label: String,
        value: AnalyticsValue,
        count: Int,
        measure: AnalyticsValue,
        measureKind: AnalyticsMeasure,
        share: Double
    ) {
        self.key = key
        self.label = label
        self.value = value
        self.count = count
        self.measure = measure
        self.measureKind = measureKind
        self.share = share
    }
}

// MARK: - Результат диаграммы

/// Состояние диаграммы. Деградация короткая: удалённый отчёт, удалённое поле
/// и пустая выборка не ломают отрисовку.
public enum AnalyticsChartStatus: Equatable, Sendable {
    case ready
    case noReport
    case noField
    case noData

    /// Короткое состояние для UI; `nil` — данные есть.
    public var title: String? {
        switch self {
        case .ready: nil
        case .noReport: deskLocalized("Нет отчёта.")
        case .noField: deskLocalized("Нет поля.")
        case .noData: deskLocalized("Нет данных.")
        }
    }
}

/// Точка диаграммы — одна группа отчёта.
public struct AnalyticsChartPoint: Equatable, Sendable {
    public var key: String
    public var label: String
    /// Значение для рисования; `0`, если агрегат пуст.
    public var value: Double
    /// Значение в тексте: число, доля в процентах или «—».
    public var text: String
    public var count: Int
    /// Доля записей группы от выборки, 0…1.
    public var share: Double

    public init(
        key: String,
        label: String,
        value: Double,
        text: String,
        count: Int,
        share: Double
    ) {
        self.key = key
        self.label = label
        self.value = value
        self.text = text
        self.count = count
        self.share = share
    }
}

/// Вычисленная диаграмма: состояние и точки. Данных не хранит.
public struct AnalyticsChartResult: Equatable, Sendable {
    public var id: String
    public var title: String
    public var kind: AnalyticsChartKind
    public var status: AnalyticsChartStatus
    /// Подпись группировки (название колонки отчёта); `nil` — без групп.
    public var groupTitle: String?
    /// Подпись значения: «Количество», «Сумма · Комментарии» и т. п.
    public var measureTitle: String
    public var points: [AnalyticsChartPoint]
    /// Итог для KPI — значение без групп.
    public var totalText: String
    public var totalRows: Int
    public var issues: [AnalyticsIssue]

    public init(
        id: String,
        title: String,
        kind: AnalyticsChartKind,
        status: AnalyticsChartStatus,
        groupTitle: String? = nil,
        measureTitle: String = "",
        points: [AnalyticsChartPoint] = [],
        totalText: String = "",
        totalRows: Int = 0,
        issues: [AnalyticsIssue] = []
    ) {
        self.id = id
        self.title = title
        self.kind = kind
        self.status = status
        self.groupTitle = groupTitle
        self.measureTitle = measureTitle
        self.points = points
        self.totalText = totalText
        self.totalRows = totalRows
        self.issues = issues
    }
}

/// Плоская запись источника: `id` и значения полей каталога.
public struct AnalyticsRecord: Equatable, Sendable {
    public var id: String
    public var values: [String: AnalyticsValue]

    public init(id: String, values: [String: AnalyticsValue] = [:]) {
        self.id = id
        self.values = values
    }

    public func value(_ field: String) -> AnalyticsValue {
        values[field] ?? .none
    }
}

/// Факты по всем локальным источникам стола. Строится из текущих моделей.
public struct AnalyticsFacts: Equatable, Sendable {
    public var tasks: [AnalyticsRecord]
    public var projects: [AnalyticsRecord]
    public var companies: [AnalyticsRecord]
    public var people: [AnalyticsRecord]
    public var artifacts: [AnalyticsRecord]
    /// События из уже загруженных дней календаря.
    public var calendarEvents: [AnalyticsRecord]
    /// Снимок списка «Напоминаний», прочитанный синхронизацией.
    public var reminders: [AnalyticsRecord]
    /// Письма из локального индекса `mail-index.json`.
    public var mail: [AnalyticsRecord]
    /// Заметки из локального индекса `notes-index.json`.
    public var notes: [AnalyticsRecord]

    public init(
        tasks: [AnalyticsRecord] = [],
        projects: [AnalyticsRecord] = [],
        companies: [AnalyticsRecord] = [],
        people: [AnalyticsRecord] = [],
        artifacts: [AnalyticsRecord] = [],
        calendarEvents: [AnalyticsRecord] = [],
        reminders: [AnalyticsRecord] = [],
        mail: [AnalyticsRecord] = [],
        notes: [AnalyticsRecord] = []
    ) {
        self.tasks = tasks
        self.projects = projects
        self.companies = companies
        self.people = people
        self.artifacts = artifacts
        self.calendarEvents = calendarEvents
        self.reminders = reminders
        self.mail = mail
        self.notes = notes
    }

    public static let empty = AnalyticsFacts()

    public func records(for source: String) -> [AnalyticsRecord]? {
        switch source {
        case AnalyticsSourceID.tasks: tasks
        case AnalyticsSourceID.projects: projects
        case AnalyticsSourceID.companies: companies
        case AnalyticsSourceID.people: people
        case AnalyticsSourceID.artifacts: artifacts
        case AnalyticsSourceID.calendarEvents: calendarEvents
        case AnalyticsSourceID.reminders: reminders
        case AnalyticsSourceID.mail: mail
        case AnalyticsSourceID.notes: notes
        default: nil
        }
    }

    public var sourceIDs: [String] {
        [
            AnalyticsSourceID.tasks,
            AnalyticsSourceID.projects,
            AnalyticsSourceID.companies,
            AnalyticsSourceID.people,
            AnalyticsSourceID.artifacts,
            AnalyticsSourceID.calendarEvents,
            AnalyticsSourceID.reminders,
            AnalyticsSourceID.mail,
            AnalyticsSourceID.notes,
        ]
    }
}

// MARK: - Нормализация

/// Нормализация строковых ключей: trim + регистронезависимо.
enum AnalyticsNormalize {
    static func text(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Число в стабильном виде: целые без `.0`, дробные — с точкой.
    static func number(_ value: Double) -> String {
        guard value.isFinite else { return "" }
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        return String(value)
    }
}
