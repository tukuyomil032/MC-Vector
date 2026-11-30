// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

@MainActor
struct RollingPercentTests {
    @Test(arguments: [(nil, nil), (0, 0), (0.309, 30), (1, 100), (-0.5, 0), (1.5, 100)])
    func finiteFractionsAreFlooredAndClamped(fraction: Double?, expected: Int?) {
        #expect(RollingPercent.percent(for: fraction) == expected)
    }

    /// Used to trap: Int(_:) ran before the clamp.
    @Test func nanFractionDoesNotCrashOrShowAnInvalidPercent() {
        #expect(RollingPercent.percent(for: .nan) == 0)
    }

    @Test func positiveInfinityClampsToOneHundred() {
        #expect(RollingPercent.percent(for: .infinity) == 100)
    }

    @Test func negativeInfinityClampsToZero() {
        #expect(RollingPercent.percent(for: -.infinity) == 0)
    }
}
