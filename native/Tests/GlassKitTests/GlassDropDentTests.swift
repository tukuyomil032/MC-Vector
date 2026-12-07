// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

struct GlassDropDentTests {
    @Test func eachPhaseHasItsExpectedScale() {
        #expect(GlassDropDent.scale(for: .rest) == 1)
        #expect(GlassDropDent.scale(for: .dented) == GlassTuning.dropDentScale)
        #expect(GlassDropDent.scale(for: .rebound) == GlassTuning.dropReboundScale)
        #expect(GlassDropDent.scale(for: .dented) < 1)
        #expect(GlassDropDent.scale(for: .rebound) > 1)
    }

    @Test func targetedDropDentsFromEveryPhase() {
        #expect(GlassDropDent.phase(after: .rest, targeted: true) == .dented)
        #expect(GlassDropDent.phase(after: .dented, targeted: true) == .dented)
        #expect(GlassDropDent.phase(after: .rebound, targeted: true) == .dented)
    }

    @Test func releasedDentReboundsThenSettlesAtRest() {
        #expect(GlassDropDent.phase(after: .dented, targeted: false) == .rebound)
        #expect(GlassDropDent.phase(after: .rebound, targeted: false) == .rest)
        #expect(GlassDropDent.phase(after: .rest, targeted: false) == .rest)
    }
}
