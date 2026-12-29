import Foundation

/// Чистые вычисления отчёта: фильтрация, группировка, агрегации, сортировка,
/// лимит и гранулярность дат. Не знает про UI и хранилище.
public enum AnalyticsEngine {
    // MARK: - Фильтрация

    public static func filter(
        _ records: [AnalyticsRecord],
        by group: AnalyticsFilterGroup,
        fields: [String: AnalyticsFieldDescriptor],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> [AnalyticsRecord] {
        guard !group.isEmpty else { return records }
        return records.filter {
            matches($0, group: group, fields: fields, calendar: calendar, now: now)
        }
    }

    public static func matches(
        _ record: AnalyticsRecord,
        group: AnalyticsFilterGroup,
        fields: [String: AnalyticsFieldDescriptor],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> Bool {
        guard !group.isEmpty else { return true }
        var results: [Bool] = []
        results.reserveCapacity(group.conditions.count + group.groups.count)
        for condition in group.conditions {
            guard let descriptor = fields[condition.field] else {
                results.append(false)
                continue
            }
            results.append(
                matches(
                    value: record.value(condition.field),
                    condition: condition,
                    descriptor: descriptor,
                    calendar: calendar,
                    now: now
                )
            )
        }
        for nested in group.groups {
            results.append(
                matches(record, group: nested, fields: fields, calendar: calendar, now: now)
            )
        }
        switch group.combinator {
        case .and:
            return results.allSatisfy { $0 }
        case .or:
            return results.contains(true)
        }
    }

    public static func matches(
        value: AnalyticsValue,
        condition: AnalyticsCondition,
        descriptor: AnalyticsFieldDescriptor,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> Bool {
        guard descriptor.type.operators.contains(condition.op) else { return false }

        switch condition.op {
        case .isEmpty:
            return value.isEmpty
        case .isNotEmpty:
            return !value.isEmpty
        case .isTrue:
            return value.booleanValue == true
        case .isFalse:
            return value.booleanValue == false
        case .equals, .inList:
            return equals(value, condition.values, type: descriptor.type)
        case .notEquals, .notInList:
            return !equals(value, condition.values, type: descriptor.type)
        case .contains:
            return contains(value, condition.values, type: descriptor.type)
        case .notContains:
            return !contains(value, condition.values, type: descriptor.type)
        case .greaterThan, .greaterOrEqual, .lessThan, .lessOrEqual, .between:
            return rangeMatch(value, op: condition.op, values: condition.values, type: descriptor.type)
        case .onDay:
            return dayMatch(value, values: condition.values)
        case .before, .after:
            return dayOrderMatch(value, op: condition.op, values: condition.values)
        case .thisDay, .thisWeek, .thisMonth, .thisQuarter, .thisYear:
            return periodMatch(value, op: condition.op, calendar: calendar, now: now)
        }
    }

    // MARK: - Отчёт

    public static func evaluate(
        report: AnalyticsReport,
        records: [AnalyticsRecord],
        fields: [String: AnalyticsFieldDescriptor],
        limit: Int? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> AnalyticsTable {
        let issues = reportIssues(report: report, fields: fields)

        var columns: [AnalyticsColumn] = []
        var seenColumns = Set<String>()
        for fieldID in report.columns where seenColumns.insert(fieldID).inserted {
            guard let descriptor = fields[fieldID] else { continue }
            columns.append(
                AnalyticsColumn(field: descriptor.id, title: descriptor.title, type: descriptor.type)
            )
        }

        let filtered = filter(records, by: report.filter, fields: fields, calendar: calendar, now: now)
        let sorted = sortedRecords(filtered, by: report.sort, fields: fields)
        let limited: [AnalyticsRecord]
        if let limit, limit > 0 {
            limited = Array(sorted.prefix(limit))
        } else {
            limited = sorted
        }

        let rows = limited.map { record in
            AnalyticsRow(
                recordID: record.id,
                cells: columns.map { record.value($0.field) }
            )
        }

        return AnalyticsTable(
            source: report.source,
            columns: columns,
            rows: rows,
            totalRows: sorted.count,
            issues: issues
        )
    }

    /// Проблемы отчёта без вычисления строк: неизвестные поля условий,
    /// колонок и сортировки, недопустимые условия.
    public static func reportIssues(
        report: AnalyticsReport,
        fields: [String: AnalyticsFieldDescriptor]
    ) -> [AnalyticsIssue] {
        var issues: [AnalyticsIssue] = []
        collectFilterIssues(report.filter, fields: fields, into: &issues)
        for fieldID in report.columns where fields[fieldID] == nil {
            appendIssue(.unknownField(fieldID), to: &issues)
        }
        for sort in report.sort where fields[sort.field] == nil {
            appendIssue(.unknownField(sort.field), to: &issues)
        }
        return issues
    }

    /// Число строк без сборки строк таблицы и сортировки: нужно для подписи
    /// отчёта в списке, где важна только мощность выборки.
    public static func rowCount(
        report: AnalyticsReport,
        facts: AnalyticsFacts,
        taskFields: [TaskFieldDefinition] = [],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> Int {
        guard let records = facts.records(for: report.source) else { return 0 }
        let fields = AnalyticsCatalog.fieldMap(for: report.source, taskFields: taskFields)
        return filter(records, by: report.filter, fields: fields, calendar: calendar, now: now).count
    }

    /// Вычисление отчёта по фактам стола. Неизвестный источник даёт пустую
    /// таблицу с состоянием, а не падение.
    public static func evaluate(
        report: AnalyticsReport,
        facts: AnalyticsFacts,
        taskFields: [TaskFieldDefinition] = [],
        limit: Int? = nil,
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> AnalyticsTable {
        guard let records = facts.records(for: report.source) else {
            return AnalyticsTable(
                source: report.source,
                columns: [],
                rows: [],
                totalRows: 0,
                issues: [.unknownSource(report.source)]
            )
        }
        let fields = AnalyticsCatalog.fieldMap(for: report.source, taskFields: taskFields)
        return evaluate(
            report: report,
            records: records,
            fields: fields,
            limit: limit,
            calendar: calendar,
            now: now
        )
    }

    // MARK: - Сортировка строк

    public static func sortedRecords(
        _ records: [AnalyticsRecord],
        by sorts: [AnalyticsSort],
        fields: [String: AnalyticsFieldDescriptor]
    ) -> [AnalyticsRecord] {
        let known = sorts.compactMap { sort -> (AnalyticsSort, AnalyticsFieldDescriptor)? in
            guard let descriptor = fields[sort.field] else { return nil }
            return (sort, descriptor)
        }
        guard !known.isEmpty else { return records }

        return records.enumerated().sorted { lhs, rhs in
            for (sort, descriptor) in known {
                let comparison = compare(
                    lhs.element.value(sort.field),
                    rhs.element.value(sort.field),
                    descriptor: descriptor,
                    direction: sort.direction
                )
                if comparison != 0 { return comparison < 0 }
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Сравнение значений с учётом направления. Пустые значения всегда в конце.
    public static func compare(
        _ lhs: AnalyticsValue,
        _ rhs: AnalyticsValue,
        descriptor: AnalyticsFieldDescriptor,
        direction: AnalyticsSortDirection = .ascending
    ) -> Int {
        if lhs.isEmpty && rhs.isEmpty { return 0 }
        if lhs.isEmpty { return 1 }
        if rhs.isEmpty { return -1 }
        let base = compareNonEmpty(lhs, rhs, descriptor: descriptor)
        return direction == .ascending ? base : -base
    }

    // MARK: - Агрегации

    public static func aggregate(
        _ records: [AnalyticsRecord],
        measure: AnalyticsMeasure,
        field: String?,
        fields: [String: AnalyticsFieldDescriptor]
    ) -> AnalyticsValue {
        switch measure {
        case .count:
            return .number(Double(records.count))
        case .share:
            return .none
        case .distinct:
            guard let field, fields[field] != nil else { return .none }
            return .number(Double(distinctCount(records, field: field)))
        case .sum, .average, .min, .max:
            guard let field,
                  let descriptor = fields[field],
                  descriptor.type.isNumeric else {
                return .none
            }
            let numbers = records.compactMap { $0.value(field).numberValue }
            guard !numbers.isEmpty else { return .none }
            switch measure {
            case .sum:
                return .number(numbers.reduce(0, +))
            case .average:
                return .number(numbers.reduce(0, +) / Double(numbers.count))
            case .min:
                return numbers.min().map { .number($0) } ?? .none
            case .max:
                return numbers.max().map { .number($0) } ?? .none
            default:
                return .none
            }
        }
    }

    public static func distinctCount(_ records: [AnalyticsRecord], field: String) -> Int {
        var keys = Set<String>()
        for record in records {
            let key = record.value(field).identityKey
            if !key.isEmpty { keys.insert(key) }
        }
        return keys.count
    }

    // MARK: - Группировка

    public static func group(
        _ records: [AnalyticsRecord],
        by fieldID: String,
        fields: [String: AnalyticsFieldDescriptor],
        granularity: AnalyticsDateGranularity = .day,
        measure: AnalyticsMeasure = .count,
        measureField: String? = nil,
        calendar: Calendar = .current
    ) -> [AnalyticsGroupResult] {
        guard let descriptor = fields[fieldID] else { return [] }

        struct Bucket {
            var key: String
            var label: String
            var value: AnalyticsValue
            var indices: [Int]
        }

        var order: [String] = []
        var buckets: [String: Bucket] = [:]

        func add(key: String, label: String, value: AnalyticsValue, index: Int) {
            if var existing = buckets[key] {
                if existing.label == emptyGroupLabel && label != emptyGroupLabel {
                    existing.label = label
                    existing.value = value
                }
                existing.indices.append(index)
                buckets[key] = existing
            } else {
                order.append(key)
                buckets[key] = Bucket(key: key, label: label, value: value, indices: [index])
            }
        }

        func addEmpty(index: Int) {
            add(key: "", label: emptyGroupLabel, value: .none, index: index)
        }

        for (index, record) in records.enumerated() {
            let value = record.value(fieldID)
            switch descriptor.type {
            case .date:
                guard let date = value.dateValue else {
                    addEmpty(index: index)
                    continue
                }
                let bucket = AnalyticsDateBucket.make(for: date, granularity: granularity, calendar: calendar)
                add(key: bucket.key, label: bucket.title, value: .date(bucket.start), index: index)
            case .multiReference:
                let references = value.referenceValues.filter { !$0.key.isEmpty }
                guard !references.isEmpty else {
                    addEmpty(index: index)
                    continue
                }
                var seen = Set<String>()
                for reference in references where seen.insert(reference.key).inserted {
                    add(
                        key: reference.key,
                        label: reference.display,
                        value: .reference(reference),
                        index: index
                    )
                }
            case .text:
                let text = value.textValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !text.isEmpty else {
                    addEmpty(index: index)
                    continue
                }
                add(key: AnalyticsNormalize.text(text), label: text, value: .text(text), index: index)
            case .bool:
                guard let flag = value.booleanValue else {
                    addEmpty(index: index)
                    continue
                }
                add(
                    key: flag ? "true" : "false",
                    label: flag ? deskLocalized("Да") : deskLocalized("Нет"),
                    value: .bool(flag),
                    index: index
                )
            case .number, .money:
                guard let number = value.numberValue else {
                    addEmpty(index: index)
                    continue
                }
                let text = AnalyticsNormalize.number(number)
                add(key: text, label: text, value: .number(number), index: index)
            case .choice, .reference:
                guard let reference = value.referenceValue, !reference.key.isEmpty else {
                    addEmpty(index: index)
                    continue
                }
                add(
                    key: reference.key,
                    label: reference.display,
                    value: .reference(reference),
                    index: index
                )
            }
        }

        let total = records.count
        let measureFieldID = measureField ?? (descriptor.type.isNumeric ? fieldID : nil)

        return order.compactMap { key -> AnalyticsGroupResult? in
            guard let bucket = buckets[key] else { return nil }
            let groupRecords = bucket.indices.map { records[$0] }
            let share = total > 0 ? Double(groupRecords.count) / Double(total) : 0
            let measureValue: AnalyticsValue
            switch measure {
            case .count:
                measureValue = .number(Double(groupRecords.count))
            case .share:
                measureValue = .number(share)
            default:
                measureValue = aggregate(
                    groupRecords,
                    measure: measure,
                    field: measureFieldID,
                    fields: fields
                )
            }
            return AnalyticsGroupResult(
                key: bucket.key,
                label: bucket.label,
                value: bucket.value,
                count: groupRecords.count,
                measure: measureValue,
                measureKind: measure,
                share: share
            )
        }
    }

    /// Сортировка групп: по подписи или по значению агрегата.
    /// При равенстве порядок — по подписи.
    public static func sortedGroups(
        _ groups: [AnalyticsGroupResult],
        by sort: AnalyticsGroupSort,
        direction: AnalyticsSortDirection = .ascending
    ) -> [AnalyticsGroupResult] {
        groups.enumerated().sorted { lhs, rhs in
            let left = lhs.element
            let right = rhs.element
            switch sort {
            case .label:
                let base = compareText(left.label, right.label)
                if base != 0 {
                    return direction == .ascending ? base < 0 : base > 0
                }
            case .value:
                switch (left.measure.numberValue, right.measure.numberValue) {
                case let (leftValue?, rightValue?):
                    if leftValue != rightValue {
                        return direction == .ascending ? leftValue < rightValue : leftValue > rightValue
                    }
                case (nil, nil):
                    break
                case (nil, _):
                    return false
                case (_, nil):
                    return true
                }
            }
            let label = compareText(left.label, right.label)
            if label != 0 { return label < 0 }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Топ-N: остальные группы сводятся в одну «Другое».
    /// Для `distinct` значение «Другого» — сумма уникальных по группам.
    public static func top(
        _ groups: [AnalyticsGroupResult],
        limit: Int,
        otherLabel: String = deskLocalized("Другое")
    ) -> [AnalyticsGroupResult] {
        guard limit > 0, groups.count > limit else { return groups }
        let sorted = sortedGroups(groups, by: .value, direction: .descending)
        let head = Array(sorted.prefix(limit))
        let tail = Array(sorted.dropFirst(limit))
        guard !tail.isEmpty else { return head }
        return head + [mergedGroup(tail, label: otherLabel)]
    }

    /// Группы диаграммы: топ-N по значению, отображение — по выбранной
    /// сортировке. «Другое» всегда в конце.
    public static func limitedGroups(
        _ groups: [AnalyticsGroupResult],
        limit: Int?,
        sort: AnalyticsChartSort,
        otherLabel: String = deskLocalized("Другое")
    ) -> [AnalyticsGroupResult] {
        var shown = groups
        var other: AnalyticsGroupResult?
        if let limit, limit > 0, groups.count > limit {
            let byValue = sortedGroups(groups, by: .value, direction: .descending)
            let tail = Array(byValue.dropFirst(limit))
            shown = Array(byValue.prefix(limit))
            if !tail.isEmpty { other = mergedGroup(tail, label: otherLabel) }
        }
        shown = sortedGroups(
            shown,
            by: sort == .label ? .label : .value,
            direction: sort.direction
        )
        if let other { shown.append(other) }
        return shown
    }

    /// Сводная группа «Другое»: количество, доля и значение складываются,
    /// средние взвешиваются по количеству, минимум и максимум берут крайние.
    private static func mergedGroup(
        _ groups: [AnalyticsGroupResult],
        label: String
    ) -> AnalyticsGroupResult {
        let kind = groups.first?.measureKind ?? .count
        let count = groups.reduce(0) { $0 + $1.count }
        let share = groups.reduce(0) { $0 + $1.share }
        return AnalyticsGroupResult(
            key: "other",
            label: label,
            value: .text(label),
            count: count,
            measure: mergedMeasure(groups, kind: kind),
            measureKind: kind,
            share: share
        )
    }

    // MARK: - Диаграмма

    /// Вычисление диаграммы по текущему отчёту и фактам. Отчёт читается
    /// заново: изменился фильтр или колонки — изменились и данные диаграммы.
    /// Удалённый отчёт даёт «Нет отчёта.», удалённое поле — «Нет поля.».
    public static func chart(
        _ chart: AnalyticsChart,
        report: AnalyticsReport?,
        records: [AnalyticsRecord],
        fields: [String: AnalyticsFieldDescriptor],
        calendar: Calendar = .current,
        now: Date = Date()
    ) -> AnalyticsChartResult {
        guard let report else {
            return AnalyticsChartResult(
                id: chart.id,
                title: chart.title,
                kind: chart.kind,
                status: .noReport,
                measureTitle: chart.measure.title
            )
        }

        let issues = reportIssues(report: report, fields: fields)

        func failed(_ status: AnalyticsChartStatus, groupTitle: String? = nil) -> AnalyticsChartResult {
            AnalyticsChartResult(
                id: chart.id,
                title: chart.title,
                kind: chart.kind,
                status: status,
                groupTitle: groupTitle,
                measureTitle: chart.measure.title,
                issues: issues
            )
        }

        // Группировка — только поле из колонок отчёта.
        var groupField: String?
        if let group = chart.groupBy {
            guard fields[group] != nil, report.columns.contains(group) else {
                return failed(.noField)
            }
            groupField = group
        }
        let groupTitle = groupField.flatMap { fields[$0]?.title }
        if chart.kind.needsGroupBy, groupField == nil {
            return failed(.noField, groupTitle: groupTitle)
        }

        var measure = chart.measure
        var valueField: String?
        if measure.needsField {
            if let field = chart.measureField {
                guard let descriptor = fields[field],
                      measure == .distinct || descriptor.type.isNumeric else {
                    return failed(.noField, groupTitle: groupTitle)
                }
                valueField = field
            } else if let group = groupField,
                      measure == .distinct || fields[group]?.type.isNumeric == true {
                valueField = group
            } else {
                valueField = report.columns
                    .compactMap { fields[$0] }
                    .first { measure == .distinct || $0.type.isNumeric }?.id
                if valueField == nil { measure = .count }
            }
        }

        let measureTitle = chartMeasureTitle(
            measure: measure,
            field: valueField,
            fields: fields
        )
        let filtered = filter(records, by: report.filter, fields: fields, calendar: calendar, now: now)

        guard !filtered.isEmpty else {
            return AnalyticsChartResult(
                id: chart.id,
                title: chart.title,
                kind: chart.kind,
                status: .noData,
                groupTitle: groupTitle,
                measureTitle: measureTitle,
                totalRows: 0,
                issues: issues
            )
        }

        guard let groupField, chart.kind != .kpi else {
            let total = measure == .share
                ? AnalyticsValue.number(1)
                : aggregate(filtered, measure: measure, field: valueField, fields: fields)
            return AnalyticsChartResult(
                id: chart.id,
                title: chart.title,
                kind: chart.kind,
                status: .ready,
                groupTitle: groupTitle,
                measureTitle: measureTitle,
                totalText: chartText(total, measure: measure),
                totalRows: filtered.count,
                issues: issues
            )
        }

        let groups = group(
            filtered,
            by: groupField,
            fields: fields,
            measure: measure,
            measureField: valueField,
            calendar: calendar
        )
        let shown = limitedGroups(groups, limit: chart.limit, sort: chart.sort)
        let points = shown.map { item in
            AnalyticsChartPoint(
                key: item.key,
                label: item.label,
                value: item.measure.numberValue ?? 0,
                text: chartText(item.measure, measure: measure),
                count: item.count,
                share: item.share
            )
        }
        let total = aggregate(filtered, measure: measure, field: valueField, fields: fields)
        return AnalyticsChartResult(
            id: chart.id,
            title: chart.title,
            kind: chart.kind,
            status: .ready,
            groupTitle: groupTitle,
            measureTitle: measureTitle,
            points: points,
            totalText: chartText(total, measure: measure),
            totalRows: filtered.count,
            issues: issues
        )
    }

    /// Подпись значения: «Количество» или «Сумма · Комментарии».
    static func chartMeasureTitle(
        measure: AnalyticsMeasure,
        field: String?,
        fields: [String: AnalyticsFieldDescriptor]
    ) -> String {
        guard measure.needsField, let field, let descriptor = fields[field] else {
            return measure.title
        }
        return "\(measure.title) · \(descriptor.title)"
    }

    /// Значение в тексте диаграммы: доля в процентах, число или «—».
    static func chartText(_ value: AnalyticsValue, measure: AnalyticsMeasure) -> String {
        guard let number = value.numberValue else { return "—" }
        if measure == .share {
            return String(format: "%.0f%%", number * 100)
        }
        return AnalyticsNormalize.number(number)
    }

    // MARK: - Сравнение значений

    private static let emptyGroupLabel = "—"

    private static func compareNonEmpty(
        _ lhs: AnalyticsValue,
        _ rhs: AnalyticsValue,
        descriptor: AnalyticsFieldDescriptor
    ) -> Int {
        switch descriptor.type {
        case .number, .money:
            guard let left = lhs.numberValue, let right = rhs.numberValue else { return 0 }
            return compareNumbers(left, right)
        case .date:
            guard let left = lhs.dateValue, let right = rhs.dateValue else { return 0 }
            return left < right ? -1 : (left == right ? 0 : 1)
        case .bool:
            guard let left = lhs.booleanValue, let right = rhs.booleanValue else { return 0 }
            return left == right ? 0 : (left ? 1 : -1)
        case .choice:
            let leftIndex = choiceIndex(lhs, options: descriptor.options)
            let rightIndex = choiceIndex(rhs, options: descriptor.options)
            if let leftIndex, let rightIndex, leftIndex != rightIndex {
                return leftIndex < rightIndex ? -1 : 1
            }
            return compareText(lhs.displayText, rhs.displayText)
        case .reference, .multiReference, .text:
            return compareText(lhs.displayText, rhs.displayText)
        }
    }

    private static func choiceIndex(_ value: AnalyticsValue, options: [AnalyticsChoiceOption]) -> Int? {
        let keys = value.matchKeys
        guard !keys.isEmpty else { return nil }
        return options.firstIndex { keys.contains(AnalyticsNormalize.text($0.value)) }
    }

    private static func compareText(_ lhs: String, _ rhs: String) -> Int {
        let left = AnalyticsNormalize.text(lhs)
        let right = AnalyticsNormalize.text(rhs)
        if left == right {
            if lhs == rhs { return 0 }
            return lhs < rhs ? -1 : 1
        }
        return left < right ? -1 : 1
    }

    private static func compareNumbers(_ lhs: Double, _ rhs: Double) -> Int {
        if lhs == rhs { return 0 }
        return lhs < rhs ? -1 : 1
    }

    private static func mergedMeasure(
        _ groups: [AnalyticsGroupResult],
        kind: AnalyticsMeasure
    ) -> AnalyticsValue {
        let numbers = groups.compactMap { $0.measure.numberValue }
        guard !numbers.isEmpty else { return .none }
        switch kind {
        case .count, .sum, .share, .distinct:
            return .number(numbers.reduce(0, +))
        case .average:
            let count = groups.reduce(0) { $0 + $1.count }
            guard count > 0 else { return .none }
            var total = 0.0
            for group in groups {
                if let value = group.measure.numberValue {
                    total += value * Double(group.count)
                }
            }
            return .number(total / Double(count))
        case .min:
            return numbers.min().map { .number($0) } ?? .none
        case .max:
            return numbers.max().map { .number($0) } ?? .none
        }
    }

    // MARK: - Условия

    private static func equals(
        _ value: AnalyticsValue,
        _ values: [AnalyticsValue],
        type: AnalyticsFieldType
    ) -> Bool {
        guard !values.isEmpty, !value.isEmpty else { return false }
        switch type {
        case .number, .money:
            guard let number = value.numberValue else { return false }
            return values.contains { conditionNumber($0) == number }
        case .date:
            guard let date = value.dateValue else { return false }
            return values.contains { conditionDate($0) == date }
        case .bool:
            guard let flag = value.booleanValue else { return false }
            return values.contains { $0.booleanValue == flag }
        case .text, .choice, .reference, .multiReference:
            let keys = values.reduce(into: Set<String>()) { result, item in
                result.formUnion(item.matchKeys)
            }
            return !value.matchKeys.isDisjoint(with: keys)
        }
    }

    private static func contains(
        _ value: AnalyticsValue,
        _ values: [AnalyticsValue],
        type: AnalyticsFieldType
    ) -> Bool {
        guard !values.isEmpty, !value.isEmpty else { return false }
        switch type {
        case .multiReference:
            return equals(value, values, type: .multiReference)
        case .text:
            let text = AnalyticsNormalize.text(value.displayText)
            return values.contains { needle in
                let normalized = AnalyticsNormalize.text(needle.displayText)
                return !normalized.isEmpty && text.contains(normalized)
            }
        default:
            return false
        }
    }

    private static func rangeMatch(
        _ value: AnalyticsValue,
        op: AnalyticsOperator,
        values: [AnalyticsValue],
        type: AnalyticsFieldType
    ) -> Bool {
        if type.isNumeric {
            guard let number = value.numberValue else { return false }
            let numbers = values.compactMap(conditionNumber)
            guard !numbers.isEmpty else { return false }
            switch op {
            case .greaterThan:
                return number > numbers[0]
            case .greaterOrEqual:
                return number >= numbers[0]
            case .lessThan:
                return number < numbers[0]
            case .lessOrEqual:
                return number <= numbers[0]
            case .between:
                guard numbers.count >= 2 else { return false }
                let bounds = numbers.prefix(2).sorted()
                return number >= bounds[0] && number <= bounds[1]
            default:
                return false
            }
        }
        if type == .date {
            guard let date = value.dateValue else { return false }
            let dates = values.compactMap(conditionDate)
            guard !dates.isEmpty else { return false }
            switch op {
            case .greaterThan:
                return date > dates[0]
            case .greaterOrEqual:
                return date >= dates[0]
            case .lessThan:
                return date < dates[0]
            case .lessOrEqual:
                return date <= dates[0]
            case .between:
                guard dates.count >= 2 else { return false }
                let bounds = dates.prefix(2).sorted()
                return date >= bounds[0] && date <= bounds[1]
            default:
                return false
            }
        }
        return false
    }

    private static func dayMatch(_ value: AnalyticsValue, values: [AnalyticsValue]) -> Bool {
        guard let date = value.dateValue else { return false }
        return values.contains { conditionDate($0) == date }
    }

    private static func dayOrderMatch(
        _ value: AnalyticsValue,
        op: AnalyticsOperator,
        values: [AnalyticsValue]
    ) -> Bool {
        guard let date = value.dateValue, let bound = values.first.flatMap(conditionDate) else {
            return false
        }
        return op == .before ? date < bound : date > bound
    }

    private static func periodMatch(
        _ value: AnalyticsValue,
        op: AnalyticsOperator,
        calendar: Calendar,
        now: Date
    ) -> Bool {
        guard let date = value.dateValue else { return false }
        let granularity: AnalyticsDateGranularity
        switch op {
        case .thisDay: granularity = .day
        case .thisWeek: granularity = .week
        case .thisMonth: granularity = .month
        case .thisQuarter: granularity = .quarter
        case .thisYear: granularity = .year
        default: return false
        }
        let factBucket = AnalyticsDateBucket.make(for: date, granularity: granularity, calendar: calendar)
        let nowDay = AnalyticsDate(date: now, calendar: calendar)
        let nowBucket = AnalyticsDateBucket.make(for: nowDay, granularity: granularity, calendar: calendar)
        return factBucket.key == nowBucket.key
    }

    private static func conditionNumber(_ value: AnalyticsValue) -> Double? {
        if let number = value.numberValue { return number }
        if case .text(let text) = value { return parseNumber(text) }
        return nil
    }

    private static func conditionDate(_ value: AnalyticsValue) -> AnalyticsDate? {
        if let date = value.dateValue { return date }
        if case .text(let text) = value { return AnalyticsDate(iso: text) }
        return nil
    }

    static func parseNumber(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let number = Double(text), number.isFinite else { return nil }
        return number
    }

    // MARK: - Проблемы отчёта

    private static func collectFilterIssues(
        _ group: AnalyticsFilterGroup,
        fields: [String: AnalyticsFieldDescriptor],
        into issues: inout [AnalyticsIssue]
    ) {
        for condition in group.conditions {
            guard let descriptor = fields[condition.field] else {
                appendIssue(.unknownField(condition.field), to: &issues)
                continue
            }
            if !descriptor.type.operators.contains(condition.op) {
                appendIssue(.invalidCondition(condition.field), to: &issues)
            }
            if condition.op.needsValue && condition.values.isEmpty {
                appendIssue(.invalidCondition(condition.field), to: &issues)
            }
            if condition.op.needsTwoValues && condition.values.count < 2 {
                appendIssue(.invalidCondition(condition.field), to: &issues)
            }
        }
        for nested in group.groups {
            collectFilterIssues(nested, fields: fields, into: &issues)
        }
    }

    private static func appendIssue(_ issue: AnalyticsIssue, to issues: inout [AnalyticsIssue]) {
        if !issues.contains(issue) {
            issues.append(issue)
        }
    }
}
