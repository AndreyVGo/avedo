import Foundation

// MARK: - Дашборд

/// Источник виджета: сохранённый отчёт или диаграмма.
/// Виджет хранит только ссылку, значения считаются из текущих данных.
public struct AnalyticsWidgetSource: Codable, Equatable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case report
        case chart
    }

    public var kind: Kind
    public var id: String

    public init(kind: Kind, id: String) {
        self.kind = kind
        self.id = id
    }

    public static func report(_ id: String) -> AnalyticsWidgetSource {
        AnalyticsWidgetSource(kind: .report, id: id)
    }

    public static func chart(_ id: String) -> AnalyticsWidgetSource {
        AnalyticsWidgetSource(kind: .chart, id: id)
    }

    private enum CodingKeys: String, CodingKey {
        case kind
        case id
    }

    /// Незнакомый вид источника читается как отчёт: файл будущей версии
    /// не теряется целиком, а виджет честно покажет «Нет отчёта.».
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? container.decodeIfPresent(Kind.self, forKey: .kind)) ?? .report
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
    }
}

/// Ширина виджета в сетке дашборда.
public enum AnalyticsWidgetSpan: String, Codable, CaseIterable, Sendable {
    case half
    case full
}

/// Высота карточки виджета.
public enum AnalyticsWidgetHeight: String, Codable, CaseIterable, Sendable {
    case small
    case medium
    case large
}

/// Виджет дашборда: ссылка на отчёт или диаграмму и место в сетке.
/// Порядок виджетов задаётся порядком массива в дашборде.
public struct AnalyticsWidget: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var source: AnalyticsWidgetSource
    public var span: AnalyticsWidgetSpan
    public var height: AnalyticsWidgetHeight
    /// Ключи, которые текущая модель не знает. Сохраняются без изменений.
    public var extras: [String: AnalyticsJSON]

    public init(
        id: String,
        source: AnalyticsWidgetSource,
        span: AnalyticsWidgetSpan = .half,
        height: AnalyticsWidgetHeight = .medium,
        extras: [String: AnalyticsJSON] = [:]
    ) {
        self.id = id
        self.source = source
        self.span = span
        self.height = height
        self.extras = extras
    }

    static let codingKeys: Set<String> = ["id", "source", "span", "height"]

    private enum CodingKeys: String, CodingKey {
        case id
        case source
        case span
        case height
    }

    /// Незнакомые ширина и высота читаются как «половина» и «средний»:
    /// раскладка не ломается, неизвестные ключи остаются в `extras`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        source = (try? container.decodeIfPresent(AnalyticsWidgetSource.self, forKey: .source))
            ?? .report("")
        span = (try? container.decodeIfPresent(AnalyticsWidgetSpan.self, forKey: .span)) ?? .half
        height = (try? container.decodeIfPresent(AnalyticsWidgetHeight.self, forKey: .height)) ?? .medium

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
        try container.encode(source, forKey: AnalyticsAnyCodingKey("source"))
        try container.encode(span, forKey: AnalyticsAnyCodingKey("span"))
        try container.encode(height, forKey: AnalyticsAnyCodingKey("height"))
        for (key, value) in extras where !Self.codingKeys.contains(key) {
            try container.encode(value, forKey: AnalyticsAnyCodingKey(key))
        }
    }
}

/// Дашборд: название и виджеты. Несколько дашбордов живут рядом
/// в `analytics.json`; порядок виджетов — порядок массива.
public struct AnalyticsDashboard: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var widgets: [AnalyticsWidget]
    /// Ключи, которые текущая модель не знает. Сохраняются без изменений.
    public var extras: [String: AnalyticsJSON]

    public init(
        id: String,
        title: String,
        widgets: [AnalyticsWidget] = [],
        extras: [String: AnalyticsJSON] = [:]
    ) {
        self.id = id
        self.title = title
        self.widgets = widgets
        self.extras = extras
    }

    static let codingKeys: Set<String> = ["id", "title", "widgets"]

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case widgets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        widgets = try container.decodeIfPresent([AnalyticsWidget].self, forKey: .widgets) ?? []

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
        try container.encode(widgets, forKey: AnalyticsAnyCodingKey("widgets"))
        for (key, value) in extras where !Self.codingKeys.contains(key) {
            try container.encode(value, forKey: AnalyticsAnyCodingKey(key))
        }
    }
}

extension AnalyticsDashboard {
    /// Строки сетки дашборда: виджет во всю ширину занимает отдельную строку,
    /// половины идут парами; порядок виджетов сохраняется.
    public var gridRows: [[AnalyticsWidget]] {
        var rows: [[AnalyticsWidget]] = []
        var halves: [AnalyticsWidget] = []
        for widget in widgets {
            if widget.span == .full {
                if !halves.isEmpty {
                    rows.append(halves)
                    halves = []
                }
                rows.append([widget])
            } else {
                halves.append(widget)
                if halves.count == 2 {
                    rows.append(halves)
                    halves = []
                }
            }
        }
        if !halves.isEmpty { rows.append(halves) }
        return rows
    }
}

// MARK: - Данные виджета

/// Состояние виджета. Деградация короткая: удалённый отчёт или диаграмма,
/// удалённое поле и пустая выборка не ломают сетку.
public enum AnalyticsWidgetStatus: Equatable, Sendable {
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

extension AnalyticsWidgetStatus {
    init(_ status: AnalyticsChartStatus) {
        switch status {
        case .ready: self = .ready
        case .noReport: self = .noReport
        case .noField: self = .noField
        case .noData: self = .noData
        }
    }

    /// Состояние таблицы отчёта в виджете. Неизвестный источник и удалённые
    /// колонки — «Нет поля.»: без поля виджет не может показать данные.
    static func table(_ table: AnalyticsTable) -> AnalyticsWidgetStatus {
        let unknownSource = table.issues.contains { issue in
            if case .unknownSource = issue { return true }
            return false
        }
        if unknownSource { return .noField }
        if table.columns.isEmpty, table.totalRows > 0 { return .noField }
        if table.rows.isEmpty { return .noData }
        return .ready
    }
}

/// Вычисленный виджет: подпись, состояние и готовые данные отчёта или диаграммы.
public struct AnalyticsWidgetResult: Equatable, Sendable {
    public var id: String
    public var source: AnalyticsWidgetSource
    public var title: String
    public var status: AnalyticsWidgetStatus
    /// Таблица отчёта; заполнена у виджета-отчёта.
    public var table: AnalyticsTable?
    /// Данные диаграммы; заполнены у виджета-диаграммы.
    public var chart: AnalyticsChartResult?

    public init(
        id: String,
        source: AnalyticsWidgetSource,
        title: String,
        status: AnalyticsWidgetStatus,
        table: AnalyticsTable? = nil,
        chart: AnalyticsChartResult? = nil
    ) {
        self.id = id
        self.source = source
        self.title = title
        self.status = status
        self.table = table
        self.chart = chart
    }
}
