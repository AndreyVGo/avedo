import Foundation

/// Вариант поля «Значение» в редакторе диаграммы: агрегат и поле отчёта.
public struct AnalyticsChartMeasureOption: Identifiable, Equatable, Sendable {
    public var measure: AnalyticsMeasure
    public var field: String?
    public var title: String

    public var id: String {
        "\(measure.rawValue)|\(field ?? "")"
    }

    public init(measure: AnalyticsMeasure, field: String?, title: String) {
        self.measure = measure
        self.field = field
        self.title = title
    }

    /// Варианты по колонкам отчёта: количество без поля, затем агрегаты каждого поля.
    /// Агрегаты берутся из типа поля, поэтому «Сумма» есть только у чисел.
    public static func options(
        columns: [AnalyticsFieldDescriptor]
    ) -> [AnalyticsChartMeasureOption] {
        var options: [AnalyticsChartMeasureOption] = [
            AnalyticsChartMeasureOption(
                measure: .count,
                field: nil,
                title: AnalyticsMeasure.count.title
            ),
        ]
        for column in columns {
            for measure in column.type.measures where measure != .count {
                options.append(
                    AnalyticsChartMeasureOption(
                        measure: measure,
                        field: column.id,
                        title: "\(measure.title) · \(column.title)"
                    )
                )
            }
        }
        return options
    }
}

/// Черновик диаграммы для редактора: параметры и приведение их к колонкам
/// текущего отчёта. Правила живут здесь, а не в SwiftUI, чтобы их можно было
/// проверить тестами.
public struct AnalyticsChartDraft: Equatable, Sendable {
    public var id: String
    public var title: String
    public var report: String
    public var kind: AnalyticsChartKind
    public var groupBy: String?
    public var measure: AnalyticsMeasure
    public var measureField: String?
    public var sort: AnalyticsChartSort
    public var limit: Int?
    public var extras: [String: AnalyticsJSON]

    public init(chart: AnalyticsChart) {
        id = chart.id
        title = chart.title
        report = chart.report
        kind = chart.kind
        groupBy = chart.groupBy
        measure = chart.measure
        measureField = chart.measureField
        sort = chart.sort
        limit = chart.limit
        extras = chart.extras
    }

    /// Диаграмма для сохранения и живого превью.
    public func chart() -> AnalyticsChart {
        AnalyticsChart(
            id: id,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines),
            report: report,
            kind: kind,
            groupBy: groupBy,
            measure: measure,
            measureField: measureField,
            sort: sort,
            limit: limit,
            extras: extras
        )
    }

    /// Пункт «Значение», выбранный сейчас.
    public var measureOptionID: String {
        AnalyticsChartMeasureOption(measure: measure, field: measure.needsField ? measureField : nil, title: "")
            .id
    }

    public mutating func select(measure option: AnalyticsChartMeasureOption) {
        measure = option.measure
        measureField = option.measure.needsField ? option.field : nil
    }

    public mutating func changeReport(
        _ id: String,
        report: AnalyticsReport?,
        fields: [String: AnalyticsFieldDescriptor]
    ) {
        guard id != self.report else { return }
        self.report = id
        normalize(report: report, fields: fields)
    }

    public mutating func changeKind(
        _ kind: AnalyticsChartKind,
        report: AnalyticsReport?,
        fields: [String: AnalyticsFieldDescriptor]
    ) {
        guard kind != self.kind else { return }
        self.kind = kind
        if limit == nil { limit = kind.defaultLimit }
        normalize(report: report, fields: fields)
    }

    /// Приводит параметры к колонкам отчёта: группировка только по колонкам,
    /// значение — по существующему полю. Если поле значения пропало, остаётся
    /// количество; лимит ограничен 1…50.
    public mutating func normalize(
        report: AnalyticsReport?,
        fields: [String: AnalyticsFieldDescriptor]
    ) {
        let columns = (report?.columns ?? []).compactMap { fields[$0] }
        let columnIDs = Set(columns.map(\.id))

        if let group = groupBy, !columnIDs.contains(group) {
            groupBy = nil
        }
        if kind.needsGroupBy, groupBy == nil {
            groupBy = columns.first?.id
        }

        if measure.needsField {
            if let field = measureField, !columnIDs.contains(field) {
                measureField = nil
            }
            if measureField == nil {
                let groupIsUsable = groupBy.flatMap { fields[$0] }.map { descriptor in
                    measure == .distinct || descriptor.type.isNumeric
                } ?? false
                if groupIsUsable {
                    measureField = groupBy
                } else {
                    measureField = columns.first {
                        measure == .distinct || $0.type.isNumeric
                    }?.id
                }
            }
            if measureField == nil {
                measure = .count
            }
        } else {
            measureField = nil
        }

        if let current = limit {
            limit = min(max(current, 1), 50)
        }
    }
}
