import Foundation

/// Черновик отчёта для редактора: значения условий хранятся текстом, как их
/// видит пользователь. Перевод в модель и проверка условий живут здесь, а не
/// в SwiftUI, чтобы правила были тестируемыми.
public struct AnalyticsReportDraft: Equatable, Sendable {
    public struct Condition: Equatable, Identifiable, Sendable {
        public var id: String
        public var field: String
        public var op: AnalyticsOperator
        public var values: [String]
        /// Исходное условие: нужно, чтобы условие по неизвестному полю
        /// сохранилось без потери типизированных значений.
        public var original: AnalyticsCondition?

        public init(
            id: String = UUID().uuidString.lowercased(),
            field: String,
            op: AnalyticsOperator,
            values: [String] = [],
            original: AnalyticsCondition? = nil
        ) {
            self.id = id
            self.field = field
            self.op = op
            self.values = values
            self.original = original
        }
    }

    public var id: String
    public var title: String
    public var source: String
    public var combinator: AnalyticsCombinator
    public var conditions: [Condition]
    public var columns: [String]
    public var sort: [AnalyticsSort]
    /// Вложенные группы фильтра сохраняются как есть.
    public var groups: [AnalyticsFilterGroup]
    public var modified: Double?
    public var extras: [String: AnalyticsJSON]

    public init(report: AnalyticsReport) {
        id = report.id
        title = report.title
        source = report.source
        combinator = report.filter.combinator
        conditions = report.filter.conditions.map { condition in
            Condition(
                field: condition.field,
                op: condition.op,
                values: condition.values.map(Self.rawValue),
                original: condition
            )
        }
        columns = report.columns
        sort = report.sort
        groups = report.filter.groups
        modified = report.modified
        extras = report.extras
    }

    /// Новый отчёт: первые три поля источника без `id`, если их хватает.
    public init(
        id: String,
        title: String,
        source: String,
        fields: [AnalyticsFieldDescriptor],
        modified: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.source = source
        combinator = .and
        conditions = []
        columns = Self.defaultColumns(fields)
        sort = []
        groups = []
        self.modified = modified
        extras = [:]
    }

    public static func defaultColumns(_ fields: [AnalyticsFieldDescriptor]) -> [String] {
        let withoutID = fields.filter { $0.id != "id" }
        let pool = withoutID.count >= 3 ? withoutID : fields
        return pool.prefix(3).map(\.id)
    }

    /// Смена источника очищает условия, колонки и сортировку: поля другого
    /// источника к отчёту не относятся.
    public mutating func changeSource(_ source: String, fields: [AnalyticsFieldDescriptor]) {
        guard source != self.source else { return }
        self.source = source
        combinator = .and
        conditions = []
        groups = []
        columns = Self.defaultColumns(fields)
        sort = []
    }

    // MARK: - Проверка

    /// Условие применимо: поле есть в каталоге, оператор допустим для типа,
    /// а значения заданы и разбираются.
    public func isValid(_ condition: Condition, fields: [String: AnalyticsFieldDescriptor]) -> Bool {
        guard let descriptor = fields[condition.field],
              descriptor.type.operators.contains(condition.op) else {
            return false
        }
        if condition.op.needsTwoValues {
            guard condition.values.count >= 2 else { return false }
            return condition.values.prefix(2).allSatisfy {
                Self.parse($0, type: descriptor.type) != nil
            }
        }
        if condition.op == .inList || condition.op == .notInList {
            return !Self.conditionValues(condition, type: descriptor.type).isEmpty
        }
        if condition.op.needsValue {
            guard !condition.values.isEmpty else { return false }
            return Self.parse(condition.values[0], type: descriptor.type) != nil
        }
        return true
    }

    /// Условие ссылается на поле, которого каталог не знает.
    public func isUnknownField(_ condition: Condition, fields: [String: AnalyticsFieldDescriptor]) -> Bool {
        fields[condition.field] == nil
    }

    // MARK: - Итоговый отчёт

    /// Отчёт для сохранения. Неизвестные поля и вложенные группы сохраняются;
    /// условия с недопустимым значением отбрасываются.
    public func report(fields: [String: AnalyticsFieldDescriptor]) -> AnalyticsReport {
        let conditions = self.conditions.compactMap { condition -> AnalyticsCondition? in
            guard let descriptor = fields[condition.field] else {
                return condition.original
            }
            guard descriptor.type.operators.contains(condition.op) else { return nil }
            if condition.op == .inList || condition.op == .notInList {
                let values = Self.conditionValues(condition, type: descriptor.type)
                guard !values.isEmpty else { return nil }
                return AnalyticsCondition(field: condition.field, op: condition.op, values: values)
            }
            if condition.op.needsTwoValues {
                guard condition.values.count >= 2,
                      let first = Self.parse(condition.values[0], type: descriptor.type),
                      let second = Self.parse(condition.values[1], type: descriptor.type) else {
                    return nil
                }
                return AnalyticsCondition(field: condition.field, op: condition.op, values: [first, second])
            }
            if condition.op.needsValue {
                guard !condition.values.isEmpty,
                      let value = Self.parse(condition.values[0], type: descriptor.type),
                      !value.isEmpty else {
                    return nil
                }
                return AnalyticsCondition(field: condition.field, op: condition.op, values: [value])
            }
            return AnalyticsCondition(field: condition.field, op: condition.op)
        }

        return AnalyticsReport(
            id: id,
            title: title,
            source: source,
            filter: AnalyticsFilterGroup(combinator: combinator, conditions: conditions, groups: groups),
            columns: columns,
            sort: sort,
            modified: modified,
            extras: extras
        )
    }

    // MARK: - Значения

    /// Значение модели в тексте редактора.
    public static func rawValue(_ value: AnalyticsValue) -> String {
        switch value {
        case .none:
            return ""
        case .text(let text):
            return text
        case .number(let number):
            return AnalyticsNormalize.number(number)
        case .date(let date):
            return date.iso
        case .bool(let flag):
            return flag ? "true" : "false"
        case .reference(let reference):
            return reference.display
        case .multiReference(let references):
            return references.map(\.display).joined(separator: ", ")
        }
    }

    /// Разбор текста редактора по типу поля. `nil` — значение не годится.
    public static func parse(_ raw: String, type: AnalyticsFieldType) -> AnalyticsValue? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        switch type {
        case .text:
            return .text(text)
        case .number, .money:
            guard let number = AnalyticsEngine.parseNumber(text) else { return nil }
            return .number(number)
        case .date:
            guard let date = AnalyticsDate(iso: text) else { return nil }
            return .date(date)
        case .bool:
            switch text.lowercased() {
            case "true", "1", "да", "yes":
                return .bool(true)
            case "false", "0", "нет", "no":
                return .bool(false)
            default:
                return nil
            }
        case .choice, .reference:
            return .reference(id: text, title: text)
        case .multiReference:
            let references = text
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { AnalyticsReference(id: $0, title: $0) }
            guard !references.isEmpty else { return nil }
            return .multiReference(references)
        }
    }

    /// Значения для условия `inList` / `notInList`: каждое через запятую —
    /// отдельная ссылка. Для остальных операторов значение одно.
    public static func conditionValues(
        _ condition: Condition,
        type: AnalyticsFieldType
    ) -> [AnalyticsValue] {
        guard condition.op == .inList || condition.op == .notInList else {
            return condition.values.prefix(condition.op.needsTwoValues ? 2 : 1).compactMap {
                parse($0, type: type)
            }
        }
        let items = condition.values
            .flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return items.map { .reference(id: $0, title: $0) }
    }
}
