// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct MotionTests {
    @Test func forcedReducedMotionOverridesTheSystemPreference() {
        let previous = Motion.forceReducedMotion
        defer { Motion.forceReducedMotion = previous }
        Motion.forceReducedMotion = true
        #expect(Motion.isReduced)
    }

    @Test func reducedMotionTransitionsCanStillBeCreated() {
        let previous = Motion.forceReducedMotion
        defer { Motion.forceReducedMotion = previous }
        Motion.forceReducedMotion = true
        _ = AnyTransition.motionFade
        _ = AnyTransition.motionRise
        _ = AnyTransition.motionSlide(edge: .leading)
        _ = AnyTransition.motionPop
        #expect(Motion.isReduced)
    }
}
