import AvedoCore
import SwiftUI

// MARK: - Общая геометрия таблиц статистики

enum AnalyticsTableLayout {
    static func cellText(_ value: AnalyticsValue) -> String {
        guard !value.isEmpty else { return "—" }
        return value.displayText
    }

    static func alignment(_ column: AnalyticsColumn) -> Alignment {
        column.type.isNumeric ? .trailing : .leading
    }

    static func width(_ column: AnalyticsColumn) -> CGFloat? {
        switch column.type {
        case .text, .multiReference:
            nil
        case .number, .money:
            108
        case .date:
            92
        case .bool:
            84
        case .choice, .reference:
            112
        }
    }
}

/// Короткое состояние пустой таблицы: неизвестный источник, нет колонок или строк.
enum AnalyticsTableState {
    static func emptyTitle(for table: AnalyticsTable) -> String? {
        let unknownSource = table.issues.contains { issue in
            if case .unknownSource = issue { return true }
            return false
        }
        if unknownSource { return "Нет источника." }
        if table.columns.isEmpty, table.totalRows > 0 { return "Нет поля." }
        if table.rows.isEmpty { return "Нет данных." }
        return nil
    }
}

/// Склонения подписей статистики. Русские формы идут через общий `Plural.word`,
/// английские — коротко, как в остальных разделах.
enum AnalyticsPlural {
    private static var isEnglish: Bool {
        Bundle.main.preferredLocalizations.first?.hasPrefix("en") == true
    }

    static func rows(_ count: Int) -> String {
        if isEnglish {
            return "\(count) \(count == 1 ? "row" : "rows")"
        }
        return "\(count) " + Plural.word(count, one: "строка", few: "строки", many: "строк")
    }

    static func widgets(_ count: Int) -> String {
        if isEnglish {
            return "\(count) \(count == 1 ? "widget" : "widgets")"
        }
        return "\(count) " + Plural.word(count, one: "виджет", few: "виджета", many: "виджетов")
    }
}

// MARK: - Карточка раздела

private struct AnalyticsCardModifier: ViewModifier {
    var padding: CGFloat
    var editing: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        content
            .padding(padding)
            .background(Color(nsColor: .controlBackgroundColor), in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    editing ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.45),
                    style: StrokeStyle(lineWidth: editing ? 1 : 0.5, dash: editing ? [4, 3] : [])
                )
            }
    }
}

extension View {
    func analyticsCard(padding: CGFloat = 12, editing: Bool = false) -> some View {
        modifier(AnalyticsCardModifier(padding: padding, editing: editing))
    }
}

// MARK: - Таблица с закреплённой шапкой

/// Таблица данных отчёта: закреплённая шапка, сортировка кликом по заголовку,
/// числа справа и собственная вертикальная прокрутка. Используется в отчёте,
/// превью редактора и компактных виджетах дашборда.
struct AnalyticsDataTableView: View {
    var table: AnalyticsTable
    var sortField: String? = nil
    var sortDirection: AnalyticsSortDirection = .ascending
    var onSort: ((String) -> Void)? = nil
    var compact: Bool = false
    var maxHeight: CGFloat? = nil
    var identifier: String = "analytics-data-table"

    private var columnSpacing: CGFloat { compact ? 8 : 12 }
    private var horizontalPadding: CGFloat { compact ? 0 : 12 }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        rowView(row)
                        Divider()
                    }
                } header: {
                    headerRow
                        .background(Color(nsColor: .controlBackgroundColor))
                }
            }
        }
        .frame(maxHeight: maxHeight)
        .accessibilityIdentifier(identifier)
    }

    private var headerRow: some View {
        HStack(spacing: columnSpacing) {
            ForEach(table.columns.indices, id: \.self) { index in
                let column = table.columns[index]
                sized(headerCell(column), column: column)
            }
        }
        .font(compact ? .caption2 : .caption)
        .foregroundStyle(.secondary)
        .frame(height: compact ? 24 : 30)
        .padding(.horizontal, horizontalPadding)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    @ViewBuilder
    private func headerCell(_ column: AnalyticsColumn) -> some View {
        let alignment = AnalyticsTableLayout.alignment(column)
        if let onSort {
            Button {
                onSort(column.field)
            } label: {
                HStack(spacing: 3) {
                    Text(column.title)
                        .lineLimit(1)
                    if sortField == column.field {
                        Image(systemName: sortDirection == .ascending ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: alignment)
            }
            .buttonStyle(.plain)
        } else {
            Text(column.title)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: alignment)
        }
    }

    private func rowView(_ row: AnalyticsRow) -> some View {
        HStack(spacing: columnSpacing) {
            ForEach(Array(table.columns.enumerated()), id: \.offset) { index, column in
                let value = row.value(at: index)
                sized(
                    Text(AnalyticsTableLayout.cellText(value))
                        .font(compact ? .caption : .callout)
                        .monospacedDigit()
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(value.isEmpty ? Color.secondary : Color.primary)
                        .frame(maxWidth: .infinity, alignment: AnalyticsTableLayout.alignment(column)),
                    column: column
                )
            }
        }
        .padding(.horizontal, horizontalPadding)
        .frame(minHeight: compact ? 27 : 32)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func sized<Content: View>(_ content: Content, column: AnalyticsColumn) -> some View {
        let alignment = AnalyticsTableLayout.alignment(column)
        if let width = AnalyticsTableLayout.width(column) {
            content.frame(width: width, alignment: alignment)
        } else {
            content.frame(maxWidth: .infinity, alignment: alignment)
        }
    }
}
