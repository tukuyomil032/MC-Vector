// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftUI
import Testing

@testable import MCVector

@Suite("DashboardView")
@MainActor
struct DashboardViewTests {
    @Test func chartsFillTheHeightLeftButNeverGoBelowTwoHundredTwenty() {
        // 900 − 300 − spacing 14 − padding 16 × 2.
        #expect(DashboardView.chartHeight(viewHeight: 900, upperHeight: 300) == CGFloat(554))
        #expect(DashboardView.chartHeight(viewHeight: 400, upperHeight: 300) == 220)
    }

    @Test func cardsGoSideBySideFromSevenHundredSixty() {
        #expect(DashboardView.isWide(760))
        #expect(!DashboardView.isWide(759))
    }

    @Test func wholeGigabytesShowAsGB() {
        #expect(DashboardView.allocatedMemory(4_096) == "4 GB")
        #expect(DashboardView.allocatedMemory(1_024) == "1 GB")
    }

    @Test func otherAllocationsShowInMegabytes() {
        let unit = L10n.t("dashboard.units.megabytes")
        #expect(DashboardView.allocatedMemory(1_536) == "1536 \(unit)")
        #expect(DashboardView.allocatedMemory(512) == "512 \(unit)")
    }

    @Test func anUnknownAllocationIsADash() {
        #expect(DashboardView.allocatedMemory(nil) == "–")
    }

    @Test func uptimeAddsTheTimeSinceTheSnapshotArrived() {
        let received = Date(timeIntervalSince1970: 10_000)
        #expect(DashboardView.uptime(elapsedMs: 3_723_000, receivedAt: received, now: received) == "01:02:03")
        #expect(DashboardView.uptime(elapsedMs: 59_000, receivedAt: received, now: received + 2) == "00:01:01")
    }

    @Test func uptimeIgnoresAClockThatWentBack() {
        let received = Date(timeIntervalSince1970: 10_000)
        #expect(DashboardView.uptime(elapsedMs: 5_000, receivedAt: received, now: received - 30) == "00:00:05")
    }

    @Test func uptimeWithoutASnapshotIsDashes() {
        #expect(DashboardView.uptime(elapsedMs: nil, receivedAt: Date(), now: Date()) == "--:--:--")
        #expect(DashboardView.uptime(elapsedMs: 1_000, receivedAt: nil, now: Date()) == "--:--:--")
    }

    @Test func uptimePastADayKeepsCountingHours() {
        let received = Date(timeIntervalSince1970: 0)
        #expect(DashboardView.uptime(elapsedMs: 90_000_000, receivedAt: received, now: received) == "25:00:00")
    }

    @Test(arguments: [(20.0, Color.green), (18, .green), (17.99, .orange), (15, .orange), (14.9, .red), (0, .red)])
    func tpsTonesFollowReactsThresholds(tps: Double, color: Color) {
        #expect(TpsTone.color(tps) == color)
        #expect(TpsTone.color(Float(tps)) == color)
    }
}
