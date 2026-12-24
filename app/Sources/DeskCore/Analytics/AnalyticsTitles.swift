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
