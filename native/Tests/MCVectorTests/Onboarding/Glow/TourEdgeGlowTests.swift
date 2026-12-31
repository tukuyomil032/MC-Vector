// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@MainActor
struct TourEdgeGlowTests {
    @Test func onlyALargeLightIsDrawnSmall() {
        #expect(TourEdgeGlow.shrink(for: CGSize(width: 320, height: 200)) == 1)
        #expect(TourEdgeGlow.shrink(for: CGSize(width: 1680, height: 1050)) == 3)
    }
}
