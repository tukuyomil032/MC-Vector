// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

struct GlassMotionTests {
    @Test func reduceMotionOverrideTakesPrecedenceOverTheSystem() {
        let forced = GlassMotion(appearance: GlassAppearance(reducesMotion: true), systemReducesMotion: false)
        let allowed = GlassMotion(appearance: GlassAppearance(reducesMotion: false), systemReducesMotion: true)
        #expect(forced.morph == nil)
        #expect(forced.slide == nil)
        #expect(forced.press == nil)
        #expect(forced.release == nil)
        #expect(forced.liquid == nil)
        #expect(forced.quick == nil)
        #expect(allowed.morph != nil)
        #expect(allowed.quick != nil)
    }

    @Test func systemReduceMotionIsUsedWithoutAnOverride() {
        let reduced = GlassMotion(appearance: GlassAppearance(), systemReducesMotion: true)
        let normal = GlassMotion(appearance: GlassAppearance(), systemReducesMotion: false)
        #expect(reduced.morph == nil)
        #expect(reduced.slide == nil)
        #expect(normal.morph != nil)
        #expect(normal.release != nil)
    }

    @Test(arguments: [(0.09, 2.0, 0.18), (0.16, 0.5, 0.08), (0.42, 4.0, 1.68)])
    func durationScalingIsMultiplicative(base: Double, slowdown: Double, expected: Double) {
        #expect(GlassMotion.scaled(base, slowdown: slowdown) == expected)
    }

    @Test func blurPulseUsesExpectedPeakAndSlowdownScaledKeyframes() {
        let timing = GlassBlurPulseTiming(slowdown: 2)
        #expect(timing.peakBlur == GlassTuning.morphBlur)
        #expect(timing.riseDuration == 0.18)
        #expect(timing.clearDuration == 0.32)
        #expect(timing.riseDuration > 0)
        #expect(timing.clearDuration > 0)
    }
}
