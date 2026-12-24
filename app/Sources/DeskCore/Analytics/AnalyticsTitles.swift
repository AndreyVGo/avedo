import Foundation

// MARK: - Подписи модели для редактора и таблицы

extension AnalyticsOperator {
    /// Подпись оператора в редакторе отчёта.
    public var title: String {
        switch self {
        case .equals: "="
        case .notEquals: "≠"
        case .contains: deskLocalized("содержит")
        case .notContains: deskLocalized("не содержит")
        case .isEmpty: deskLocalized("пусто")
        case .isNotEmpty: deskLocalized("не пусто")
        case .greaterThan: ">"
        case .greaterOrEqual: "≥"
        case .lessThan: "<"
        case .lessOrEqual: "≤"
        case .between: deskLocalized("между")
        case .inList: deskLocalized("входит")
        case .notInList: deskLocalized("не входит")
        case .isTrue: deskLocalized("истина")
        case .isFalse: deskLocalized("ложь")
        case .onDay: deskLocalized("в день")
        case .before: deskLocalized("до")
        case .after: deskLocalized("после")
        case .thisDay: deskLocalized("этот день")
        case .thisWeek: deskLocalized("эта неделя")
        case .thisMonth: deskLocalized("этот месяц")
        case .thisQuarter: deskLocalized("этот квартал")
        case .thisYear: deskLocalized("этот год")
        }
    }
}

extension AnalyticsCombinator {
    /// Подпись комбинатора условий.
    public var title: String {
        switch self {
        case .and: deskLocalized("И")
        case .or: deskLocalized("ИЛИ")
        }
    }
}

extension AnalyticsSortDirection {
    /// Знак направления сортировки.
    public var symbol: String {
        switch self {
        case .ascending: "↑"
        case .descending: "↓"
        }
    }
}

extension AnalyticsMeasure {
    /// Подпись агрегата в редакторе диаграммы.
    public var title: String {
        switch self {
        case .count: deskLocalized("Количество")
        case .distinct: deskLocalized("Уникальные")
        case .sum: deskLocalized("Сумма")
        case .average: deskLocalized("Среднее")
        case .min: deskLocalized("Минимум")
        case .max: deskLocalized("Максимум")
        case .share: deskLocalized("Доля")
        }
    }

    /// Нужно ли агрегату поле значения: `count` и `share` считаются без него.
    public var needsField: Bool {
        switch self {
        case .count, .share: false
        case .distinct, .sum, .average, .min, .max: true
        }
    }
}

extension AnalyticsChartKind {
    /// Подпись типа диаграммы.
    public var title: String {
        switch self {
        case .kpi: "KPI"
        case .bars: deskLocalized("Полосы")
        case .column: deskLocalized("Колонки")
        case .line: deskLocalized("Линия")
        case .pie: deskLocalized("Круг")
        case .funnel: deskLocalized("Воронка")
        case .table: deskLocalized("Таблица")
        }
    }

    /// Лимит групп по умолчанию: топ-8, у таблицы — без лимита.
    public var defaultLimit: Int? {
        switch self {
        case .kpi, .table: nil
        case .bars, .column, .line, .pie, .funnel: 8
        }
    }
}

extension AnalyticsChartSort {
    /// Подпись сортировки групп.
    public var title: String {
        switch self {
        case .value: deskLocalized("По значению")
        case .label: deskLocalized("По подписи")
        }
    }

    /// Направление, с которым диаграмма показывает группы.
    public var direction: AnalyticsSortDirection {
        switch self {
        case .value: .descending
        case .label: .ascending
        }
    }
}
