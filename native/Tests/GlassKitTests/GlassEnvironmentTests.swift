// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

struct GlassEnvironmentTests {
    @Test func appearanceStoresEveryOverride() {
        let appearance = GlassAppearance(forcesFallback: true, slowdown: 3.5, reducesMotion: true)
        #expect(appearance.forcesFallback)
        #expect(appearance.slowdown == 3.5)
        #expect(appearance.reducesMotion == true)
        #expect(!appearance.usesLiquidGlass)
    }

    @Test func appearanceDefaultsAreSystemDriven() {
        let appearance = GlassAppearance()
        #expect(!appearance.forcesFallback)
        #expect(appearance.slowdown == 1)
        #expect(appearance.reducesMotion == nil)
    }
}
