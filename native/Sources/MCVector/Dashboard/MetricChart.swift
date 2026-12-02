// SPDX-License-Identifier: GPL-3.0-or-later

import Charts
import GlassKit
import SwiftUI

/// A live 60-second line chart. The x axis (seconds since startup) moves every
/// frame from the newest snapshot, so the line flows instead of jumping every
/// two seconds; the last value is carried to "now" until the next point arrives.
struct MetricChart: View {
    let title: String
    let symbol: String
    let emptyText: String
    /// (seconds since startup, value)
    let points: [(Double, Double)]
    /// Seconds since startup at the newest snapshot, and when it arrived.
    let snapshotSeconds: Double
    let receivedAt: Date?
    /// A fixed y range, or nil to fit the values.
    let yDomain: ClosedRange<Double>?
    let axisLabel: (Double) -> String
    let valueLabel: (Double) -> String
    var color: Color = .accentColor
    /// The smallest top of a fitted y axis.
    var minimumTop: Double = 1
    @State private var hoveredX: Double?

    var body: some View {
        DashboardCard(title: title, symbol: symbol, tint: color, accessory: hoverAccessory) {
            if points.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    chart(now: now(at: context.date))
                }
                .frame(minHeight: 0, maxHeight: .infinity)
            }
        }
    }

    /// The live right edge. It stops a few seconds past the last snapshot, so a
    /// stopped feed does not keep scrolling into emptiness.
    private func now(at date: Date) -> Double {
        Self.liveEdge(snapshotSeconds: snapshotSeconds, receivedAt: receivedAt, now: date)
    }

    /// The snapshot's time plus up to 4 s since it arrived.
    static func liveEdge(snapshotSeconds: Double, receivedAt: Date?, now: Date) -> Double {
        guard let receivedAt else { return snapshotSeconds }
        return snapshotSeconds + min(max(0, now.timeIntervalSince(receivedAt)), 4)
    }

    private var fittedDomain: ClosedRange<Double> {
        Self.fittedDomain(points: points, fixed: yDomain, minimumTop: minimumTop)
    }

    /// The fixed domain, or 0 to a nice ceiling 20 % above the highest value.
    static func fittedDomain(points: [(Double, Double)], fixed: ClosedRange<Double>?, minimumTop: Double)
        -> ClosedRange<Double>
    {
        if let fixed { return fixed }
        let top = (points.map(\.1).max() ?? 1) * 1.2
        // A floor keeps tiny values (a stand-in process) from crowding the labels.
        return 0...niceCeiling(max(top, minimumTop))
    }

    /// The point closest to `x` in time.
    static func nearest(_ points: [(Double, Double)], to time: Double) -> (Double, Double)? {
        points.min { abs($0.0 - time) < abs($1.0 - time) }
    }

    /// The points plus the last value carried to the live edge.
    static func series(_ points: [(Double, Double)], now: Double) -> [(Double, Double)] {
        points + (points.last.map { [(now, $0.1)] } ?? [])
    }

    /// The last 60 s, at least one second wide.
    static func window(now: Double) -> ClosedRange<Double> {
        let start = max(0, now - 60)
        return start...max(now, start + 1)
    }

    /// Rounds up to 1, 2 or 5 times a power of ten (1,500 → 2,000; 340 → 500).
    static func niceCeiling(_ value: Double) -> Double {
        let magnitude = pow(10, floor(log10(value)))
        for step in [1.0, 2.0, 2.5, 5.0, 10.0] where step * magnitude >= value {
            return step * magnitude
        }
        return 10 * magnitude
    }

    private var hoveredPoint: (Double, Double)? {
        guard let hoveredX else { return nil }
        return Self.nearest(points, to: hoveredX)
    }

    private var hoverAccessory: AnyView? {
        guard let hoveredPoint else { return nil }
        return AnyView(
            Text("\(Int(hoveredPoint.0))s · \(valueLabel(hoveredPoint.1))")
                .font(.callout)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        )
    }

    private func chart(now: Double) -> some View {
        // Carry the last value to the live edge so the line always reaches it.
        let series = Self.series(points, now: now)
        return Chart {
            ForEach(series.indices, id: \.self) { index in
                AreaMark(x: .value("s", series[index].0), y: .value("v", series[index].1))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(
                        LinearGradient(
                            colors: [color.opacity(0.28), color.opacity(0.02)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                LineMark(x: .value("s", series[index].0), y: .value("v", series[index].1))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            if let hoveredPoint {
                RuleMark(x: .value("s", hoveredPoint.0))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                PointMark(x: .value("s", hoveredPoint.0), y: .value("v", hoveredPoint.1))
                    .foregroundStyle(color)
                    .symbolSize(50)
            }
        }
        .chartXScale(domain: Self.window(now: now))
        .chartYScale(domain: fittedDomain)
        .animation(Motion.standard, value: fittedDomain)
        .chartXAxis {
            AxisMarks(values: .stride(by: 10)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                AxisValueLabel {
                    if let seconds = value.as(Double.self) { Text("\(Int(seconds))s") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 5)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                AxisValueLabel {
                    // A fixed label width keeps the plot areas of side-by-side charts equal.
                    if let number = value.as(Double.self) {
                        Text(axisLabel(number))
                            .frame(minWidth: 40, alignment: .trailing)
                    }
                }
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        hoveredX = proxy.value(atX: location.x, as: Double.self)
                    case .ended:
                        hoveredX = nil
                    }
                }
        }
    }
}
