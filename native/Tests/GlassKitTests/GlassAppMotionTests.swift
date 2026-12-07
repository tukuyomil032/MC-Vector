// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

struct GlassAppMotionTests {
    @Test(arguments: [(-1.0, 1.0), (0.0, 1.0), (0.5, 0.5), (1.0, 0.0), (2.0, 0.0)])
    func progressBlurClampsFraction(fraction: Double, remaining: Double) {
        let expected = GlassTuning.progressBlur * CGFloat(remaining)
        #expect(GlassProgressFocus.blur(fraction: fraction, reduces: false) == expected)
    }

    @Test func progressBlurSupportsCustomMaximumAndReducedMotion() {
        #expect(GlassProgressFocus.blur(fraction: 0.25, reduces: false, maximum: 8) == 6)
        #expect(GlassProgressFocus.blur(fraction: 0, reduces: true, maximum: 8) == 0)
    }

    @Test func aBackupStartsThreePointsBlurred() {
        #expect(GlassProgressFocus.blur(fraction: 0, reduces: false) == 3)
    }
}
