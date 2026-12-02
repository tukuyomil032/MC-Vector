// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

@MainActor
struct GlassShadersTests {
    @Test func clampedPullKeepsValuesAtTheBoundary() {
        let limit = GlassTuning.contentPull
        #expect(
            GlassContentShader.clampedPull(CGSize(width: limit, height: -limit)) == CGSize(width: limit, height: -limit)
        )
    }
}
