// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

@MainActor
struct GlassPressTests {
    @Test func pressStylesExposeAllSupportedModes() {
        #expect(GlassPressStyle.allCases == [.system, .spring, .shader])
    }

    @Test func sidewaysLimitsUseTheTuningReach() {
        let limits = GlassStretchLimits.sideways
        #expect(limits.leading == GlassTuning.sideReach)
        #expect(limits.trailing == GlassTuning.sideReach)
        #expect(limits.top == .infinity)
        #expect(limits.bottom == .infinity)
    }

    @Test func contentShaderPullClampsEachAxisIndependently() {
        #expect(GlassContentShader.clampedPull(CGSize(width: 12, height: -8)) == CGSize(width: 3, height: -3))
        #expect(GlassContentShader.clampedPull(CGSize(width: 2, height: -1)) == CGSize(width: 2, height: -1))
    }
}
