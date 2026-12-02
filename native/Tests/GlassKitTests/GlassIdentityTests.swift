// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassIdentityTests {
    @Test func identityModifierCanBeAppliedToAView() {
        let namespace = Namespace().wrappedValue
        _ = Text("Identity").glassIdentity("settings", in: namespace)
        #expect(GlassAppearance(forcesFallback: true).usesLiquidGlass == false)
    }
}
