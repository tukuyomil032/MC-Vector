// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

struct GlassTuningTests {
    @Test func toolbarAndGroupDimensionsStayRelated() {
        #expect(GlassTuning.spaceWidth == GlassTuning.groupGap)
        #expect(GlassTuning.sideReach == GlassTuning.groupGap - 3)
        #expect(GlassTuning.toolbarHeight == 36)
        #expect(GlassTuning.toolbarButtonWidth == 38)
        #expect(GlassTuning.toolbarMenuWidth > GlassTuning.toolbarButtonWidth)
    }

    @Test(arguments: [CGFloat(-900), -90, -1, 0, 1, 90, 900])
    func rubberBandIsOddAndBounded(drag: CGFloat) {
        let positive = GlassTuning.rubberBand(abs(drag), limit: 8, resistance: 90)
        let actual = GlassTuning.rubberBand(drag, limit: 8, resistance: 90)
        #expect(abs(actual) <= 8)
        #expect(actual == (drag < 0 ? -positive : positive))
        #expect(GlassTuning.rubberBand(-drag, limit: 8, resistance: 90) == -actual)
    }

    @Test func rubberBandApproachesButDoesNotExceedItsLimit() {
        #expect(GlassTuning.rubberBand(0, limit: 8, resistance: 90) == 0)
        #expect(GlassTuning.rubberBand(90, limit: 8, resistance: 90) == 4)
        #expect(GlassTuning.rubberBand(1_000_000, limit: 8, resistance: 90) < 8)
    }
}
