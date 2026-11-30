// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct RollingNumberTests {
    @Test func numericAndTextRollingModifiersAcceptDistinctTriggers() {
        _ = Text("42").rollingNumber(42)
        _ = Text("1 / 2").rollingText("1 / 2")
        _ = Text("0.5").rollingNumber(0.5)
        #expect(GlassTuning.morphBlur > 0)
    }
}
