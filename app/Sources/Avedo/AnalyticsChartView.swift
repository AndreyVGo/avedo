import AvedoCore
import SwiftUI

/// Карточка диаграммы: название, действия и отрисовка по текущим данным отчёта.
struct AnalyticsChartCard: View {
    @ObservedObject var model: AvedoModel
    var chart: AnalyticsChart
    var large: Bool = false
    var onEdit: () -> Void
    var onDelete: () -> Void

    var body: some View {
        let result = model.analyticsChartResult(for: chart)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(chart.title.isEmpty ? chart.kind.title : chart.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if !chart.title.isEmpty {
                    Text(chart.kind.title)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                EllipsisMenu(
                    label: "Действия с диаграммой",
                    identifier: "analytics-chart-menu-\(chart.id)"
                ) {
                    Button("Изменить") { onEdit() }
                    Divider()
                    Button("Удалить", role: .destructive) { onDelete() }
                }
            }
            AnalyticsChartContentView(result: result)
                .frame(
                    maxWidth: .infinity,
                    minHeight: large ? 140 : 104,
                    alignment: .topLeading
                )
        }
        .frame(maxWidth: .infinity, minHeight: large ? 196 : 140, alignment: .topLeading)
        .analyticsCard()
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("analytics-chart-\(chart.id)")
    }
}

/// Отрисовка диаграммы системными цветами. Данные приходят готовыми из
/// `AnalyticsEngine`; пустые состояния короткие.
struct AnalyticsChartContentView: View {
    var result: AnalyticsChartResult

    var body: some View {
        if let title = result.status.title {
            Text(LocalizedStringKey(title))
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("analytics-chart-state")
        } else {
            switch result.kind {
            case .kpi:
                KPIChart(result: result)
            case .bars:
                BarsChart(points: result.points)
            case .column:
                ColumnsChart(points: result.points)
            case .line:
                LineChart(points: result.points)
            case .pie:
                PieChart(points: result.points)
            case .funnel:
                FunnelChart(points: result.points)
            case .table:
                ChartTable(result: result)
            }
        }
    }
}

// MARK: - KPI

private struct KPIChart: View {
    var result: AnalyticsChartResult

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(result.totalText)
                .font(.system(size: 26, weight: .semibold).monospacedDigit())
                .lineLimit(1)
            Text(result.measureTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Общее

private enum ChartMetrics {
    static let labelWidth: CGFloat = 92
    static let valueWidth: CGFloat = 56
    static let lineHeight: CGFloat = 100
    static let barHeight: CGFloat = 10

    static func fraction(_ value: Double, of maxValue: Double) -> Double {
        guard maxValue > 0 else { return 0 }
        return min(max(abs(value) / maxValue, 0), 1)
    }

    static func opacity(_ index: Int) -> Double {
        let levels: [Double] = [1.0, 0.78, 0.62, 0.5, 0.4, 0.32, 0.26, 0.2, 0.16, 0.13, 0.1, 0.08]
        return levels[index % levels.count]
    }

    static func maxValue(_ points: [AnalyticsChartPoint]) -> Double {
        points.map { abs($0.value) }.max() ?? 0
    }
}

private struct ChartLabel: View {
    var text: String
    var width: CGFloat? = nil

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(width: width, alignment: .leading)
    }
}

private struct ChartValue: View {
    var text: String
    var width: CGFloat? = nil

    var body: some View {
        Text(text)
            .font(.caption.monospacedDigit())
            .lineLimit(1)
            .frame(width: width, alignment: .trailing)
    }
}

// MARK: - Полосы

private struct BarsChart: View {
    var points: [AnalyticsChartPoint]

    var body: some View {
        let maxValue = ChartMetrics.maxValue(points)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(points.indices, id: \.self) { index in
                let point = points[index]
                HStack(spacing: 8) {
                    ChartLabel(text: point.label, width: ChartMetrics.labelWidth)
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(nsColor: .quaternaryLabelColor))
                                .opacity(0.3)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor)
                                .frame(
                                    width: max(
                                        2,
                                        geometry.size.width * ChartMetrics.fraction(point.value, of: maxValue)
                                    )
                                )
                        }
                        .frame(height: ChartMetrics.barHeight)
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 16)
                    ChartValue(text: point.text, width: ChartMetrics.valueWidth)
                }
            }
        }
    }
}

// MARK: - Колонки

private struct ColumnsChart: View {
    var points: [AnalyticsChartPoint]

    var body: some View {
        let maxValue = ChartMetrics.maxValue(points)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(points.indices, id: \.self) { index in
                    let point = points[index]
                    VStack(spacing: 4) {
                        Text(point.text)
                            .font(.caption2.monospacedDigit())
                            .lineLimit(1)
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.accentColor)
                            .frame(height: max(2, 88 * ChartMetrics.fraction(point.value, of: maxValue)))
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                }
            }
            HStack(spacing: 8) {
                ForEach(points.indices, id: \.self) { index in
                    Text(points[index].label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

// MARK: - Линия

private struct LineChart: View {
    var points: [AnalyticsChartPoint]

    var body: some View {
        let maxValue = ChartMetrics.maxValue(points)
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                let size = geometry.size
                ZStack {
                    if points.count > 1 {
                        Path { path in
                            for (index, point) in points.enumerated() {
                                let position = self.position(
                                    index: index,
                                    value: point.value,
                                    maxValue: maxValue,
                                    size: size
                                )
                                if index == 0 {
                                    path.move(to: position)
                                } else {
                                    path.addLine(to: position)
                                }
                            }
                        }
                        .stroke(Color.accentColor, lineWidth: 2)
                    }
                    ForEach(points.indices, id: \.self) { index in
                        Circle()
                            .fill(Color.accentColor)
                            .frame(width: 5, height: 5)
                            .position(
                                self.position(
                                    index: index,
                                    value: points[index].value,
                                    maxValue: maxValue,
                                    size: size
                                )
                            )
                    }
                }
            }
            .frame(height: ChartMetrics.lineHeight)
            HStack(spacing: 8) {
                ForEach(points.indices, id: \.self) { index in
                    Text(points[index].label)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func position(
        index: Int,
        value: Double,
        maxValue: Double,
        size: CGSize
    ) -> CGPoint {
        let steps = CGFloat(max(points.count - 1, 1))
        let x = points.count == 1 ? size.width / 2 : size.width * CGFloat(index) / steps
        let y = size.height - size.height * CGFloat(ChartMetrics.fraction(value, of: maxValue))
        let clamped = min(max(y, 2), size.height - 2)
        return CGPoint(x: min(max(x, 2), size.width - 2), y: clamped)
    }
}

// MARK: - Круг

private struct PieChart: View {
    var points: [AnalyticsChartPoint]

    private var total: Double {
        points.reduce(0) { $0 + abs($1.value) }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Canvas { context, size in
                let side = min(size.width, size.height)
                let rect = CGRect(
                    x: (size.width - side) / 2,
                    y: (size.height - side) / 2,
                    width: side,
                    height: side
                )
                draw(in: &context, rect: rect)
            }
            .frame(width: 104, height: 104)
            legend
        }
    }

    private func draw(in context: inout GraphicsContext, rect: CGRect) {
        guard total > 0 else { return }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = rect.width / 2
        var start = Angle.degrees(-90)
        for (index, point) in points.enumerated() {
            let share = abs(point.value) / total
            guard share > 0 else { continue }
            let color = Color.accentColor.opacity(ChartMetrics.opacity(index))
            if share >= 0.9999 {
                context.fill(Path(ellipseIn: rect), with: .color(color))
                break
            }
            let end = start + .degrees(share * 360)
            var path = Path()
            path.move(to: center)
            path.addArc(
                center: center,
                radius: radius,
                startAngle: start,
                endAngle: end,
                clockwise: false
            )
            path.closeSubpath()
            context.fill(path, with: .color(color))
            start = end
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(points.indices, id: \.self) { index in
                let point = points[index]
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor.opacity(ChartMetrics.opacity(index)))
                        .frame(width: 7, height: 7)
                    Text(point.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(point.text)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Воронка

private struct FunnelChart: View {
    var points: [AnalyticsChartPoint]

    var body: some View {
        let ordered = points.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.value == rhs.element.value { return lhs.offset < rhs.offset }
                return abs(lhs.element.value) > abs(rhs.element.value)
            }
            .map(\.element)
        let maxValue = ChartMetrics.maxValue(ordered)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(ordered.indices, id: \.self) { index in
                let point = ordered[index]
                HStack(spacing: 8) {
                    ChartLabel(text: point.label, width: ChartMetrics.labelWidth)
                    GeometryReader { geometry in
                        HStack(spacing: 0) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.accentColor.opacity(ChartMetrics.opacity(index)))
                                .frame(
                                    width: max(
                                        2,
                                        geometry.size.width * ChartMetrics.fraction(point.value, of: maxValue)
                                    )
                                )
                            Spacer(minLength: 0)
                        }
                        .frame(height: 12)
                        .frame(maxHeight: .infinity, alignment: .center)
                    }
                    .frame(height: 18)
                    ChartValue(text: point.text, width: ChartMetrics.valueWidth)
                }
            }
        }
    }
}

// MARK: - Таблица

private struct ChartTable: View {
    var result: AnalyticsChartResult

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if result.points.isEmpty {
                HStack(spacing: 8) {
                    Text(result.measureTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(result.totalText)
                        .font(.callout.monospacedDigit())
                }
                .padding(.vertical, 4)
            } else {
                HStack(spacing: 8) {
                    Text(result.groupTitle ?? "")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(result.measureTitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .padding(.bottom, 4)
                Divider()
                ForEach(result.points.indices, id: \.self) { index in
                    let point = result.points[index]
                    HStack(spacing: 8) {
                        Text(point.label)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 4)
                        Text(point.text)
                            .font(.callout.monospacedDigit())
                            .lineLimit(1)
                    }
                    .padding(.vertical, 4)
                    if index < result.points.count - 1 {
                        Divider()
                    }
                }
            }
        }
    }
}
