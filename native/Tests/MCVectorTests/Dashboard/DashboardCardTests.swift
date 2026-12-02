// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// AnimatedValue, the big number on the dashboard cards.
@Suite("DashboardCard")
struct DashboardCardTests {
    let percent: (Double) -> String = { "\(Int($0))" }

    @Test func aValueIsFormatted() {
        #expect(AnimatedValue.text(42.7, format: percent) == "42")
        #expect(AnimatedValue.text(0, format: percent) == "0")
    }

    @Test func noValueShowsDashes() {
        #expect(AnimatedValue.text(nil, format: percent) == "--")
    }

    @Test func theUnitFollowsAValueOnly() {
        #expect(AnimatedValue.showsUnit(value: 1, unit: "%"))
        #expect(AnimatedValue.showsUnit(value: 0, unit: "MB"))
        #expect(!AnimatedValue.showsUnit(value: nil, unit: "%"))
        #expect(!AnimatedValue.showsUnit(value: 1, unit: ""))
    }
}
