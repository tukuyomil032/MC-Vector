// SPDX-License-Identifier: GPL-3.0-or-later

import Aurora
import Testing

@testable import MCVector

struct TourGlowPaletteTests {
    @Test func goesFromGrayToAppleIntelligence() {
        #expect(TourGlowPalette.palette(at: 0) == .monochrome)
        #expect(TourGlowPalette.palette(at: 1) == .appleIntelligence)
        #expect(TourGlowPalette.palette(at: 7) == .appleIntelligence)
    }

    @Test(arguments: [true, false]) func everyPageIsMoreColorful(hasAI: Bool) {
        let steps = TourPage.shown(hasAI: hasAI).map { TourGlowPalette.progress(of: $0, hasAI: hasAI) }
        #expect(steps.first == 0)
        #expect(steps.last == 1)
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 })
    }

    @Test func thePageThatLeftTheTourCountsAsTheOneBefore() {
        #expect(
            TourGlowPalette.progress(of: .models, hasAI: false)
                == TourGlowPalette.progress(of: .providers, hasAI: false))
    }
}
