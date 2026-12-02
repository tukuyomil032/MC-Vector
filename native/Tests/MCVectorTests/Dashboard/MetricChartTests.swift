// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("MetricChart")
@MainActor
struct MetricChartTests {
    @Test(arguments: [
        (0.3, 0.5), (1.0, 1.0), (1.5, 2.0), (2.1, 2.5), (3.4, 5.0), (7.0, 10.0), (340, 500), (1_500, 2_000),
        (2_000, 2_000), (64, 100), (99.9, 100),
    ])
    func ceilingsRoundUpToOneTwoTwoAndAHalfOrFive(value: Double, expected: Double) {
        #expect(abs(MetricChart.niceCeiling(value) - expected) < 1e-9)
    }

    @Test(arguments: [0.07, 3, 12, 999, 123_456])
    func theCeilingIsNeverBelowTheValue(value: Double) {
        #expect(MetricChart.niceCeiling(value) >= value)
    }

    @Test func theLiveEdgeIsTheSnapshotWithoutAnArrivalTime() {
        #expect(MetricChart.liveEdge(snapshotSeconds: 30, receivedAt: nil, now: Date()) == 30)
    }

    @Test func theLiveEdgeMovesUpToFourSecondsPastTheSnapshot() {
        let received = Date(timeIntervalSince1970: 1_000)
        #expect(MetricChart.liveEdge(snapshotSeconds: 30, receivedAt: received, now: received + 2) == 32)
        #expect(MetricChart.liveEdge(snapshotSeconds: 30, receivedAt: received, now: received + 60) == 34)
        #expect(MetricChart.liveEdge(snapshotSeconds: 30, receivedAt: received, now: received - 5) == 30)
    }

    @Test func aFixedDomainIsKept() {
        #expect(MetricChart.fittedDomain(points: [(0, 500)], fixed: 0...100, minimumTop: 1) == 0...100)
    }

    @Test func aFittedDomainLeavesRoomAboveTheHighestValue() {
        #expect(MetricChart.fittedDomain(points: [(0, 100), (1, 400)], fixed: nil, minimumTop: 1) == 0...500)
    }

    @Test func tinyValuesUseTheMinimumTop() {
        #expect(MetricChart.fittedDomain(points: [(0, 2)], fixed: nil, minimumTop: 64) == 0...100)
        #expect(MetricChart.fittedDomain(points: [], fixed: nil, minimumTop: 1) == 0...2)
    }

    @Test func theNearestPointWinsAndTiesGoToTheEarlier() {
        let points = [(0.0, 1.0), (10, 2), (20, 3)]
        #expect(MetricChart.nearest(points, to: 12)?.1 == 2)
        #expect(MetricChart.nearest(points, to: 15)?.1 == 2)
        #expect(MetricChart.nearest(points, to: -50)?.1 == 1)
        #expect(MetricChart.nearest([], to: 3) == nil)
    }

    @Test func theSeriesReachesTheLiveEdgeWithTheLastValue() {
        let series = MetricChart.series([(1, 5), (2, 7)], now: 6)
        #expect(series.count == 3)
        #expect(series.last?.0 == 6)
        #expect(series.last?.1 == 7)
        #expect(MetricChart.series([], now: 6).isEmpty)
    }

    @Test func theWindowIsTheLastSixtySecondsAndNeverEmpty() {
        #expect(MetricChart.window(now: 100) == 40...100)
        #expect(MetricChart.window(now: 30) == 0...30)
        #expect(MetricChart.window(now: 0) == 0...1)
    }
}
