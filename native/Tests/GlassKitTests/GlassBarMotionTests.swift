// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import GlassKit

struct GlassBarMotionTests {
    @Test func landingDelaysEachButtonByItsPlace() {
        let event = GlassBarLandingEvent(ids: ["a", "b", "c"], count: 1, time: .distantPast)
        #expect(event.id == "a")
        #expect(event.delay(for: "a") == 0)
        #expect(abs((event.delay(for: "c") ?? -1) - 2 * GlassTuning.landingWaveStep) < 1e-9)
        #expect(event.delay(for: "missing") == nil)
    }

    @Test func emptyLandingHasNoButton() {
        let event = GlassBarLandingEvent(ids: [], count: 0, time: .distantPast)
        #expect(event.id.isEmpty)
        #expect(event.delay(for: "") == nil)
    }
}
