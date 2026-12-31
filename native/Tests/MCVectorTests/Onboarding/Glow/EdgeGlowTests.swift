// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@MainActor
struct EdgeGlowTests {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func colorsFadeFromWhereTheyAre() {
        let glow = EdgeGlow(began: start)
        glow.go(to: 0.5, at: start + 10)
        #expect(glow.shownProgress(at: 10) == 0)
        let halfway = glow.shownProgress(at: 10 + EdgeGlow.colorChange / 2)
        #expect(halfway > 0 && halfway < 0.5)
        // Back again before it has arrived.
        glow.go(to: 0, at: start + 10 + EdgeGlow.colorChange / 2)
        #expect(abs(glow.shownProgress(at: 10 + EdgeGlow.colorChange / 2) - halfway) < 1e-9)
        #expect(glow.shownProgress(at: 20) == 0)
    }

    @Test func aTourThatStartsFurtherOnHasThoseColorsAtOnce() {
        let progress = TourGlowPalette.progress(of: .assistant, hasAI: true)
        let glow = EdgeGlow(progress: progress, began: start)
        glow.go(to: progress, at: start)
        #expect(progress > 0)
        #expect(glow.shownProgress(at: 0) == progress)
    }

    @Test func forgetsOldPulses() {
        let glow = EdgeGlow(began: start)
        for second in 0..<30 { glow.react(to: .next, at: start + Double(second)) }
        #expect(glow.pulses.count <= Int(TourGlowMotion.memory) + 1)
    }

    @Test func goingBackCancelsAMergeThatHasNotCome() {
        let glow = EdgeGlow(began: start)
        glow.react(to: .next, at: start + 1)
        glow.react(to: .merge, after: 2, at: start + 1)
        glow.cancelMerge(at: start + 2)
        #expect(glow.pulses.map(\.event) == [.next])
    }

    @Test func lateColoringStaysGrayLonger() {
        #expect(EdgeGlow.Coloring.late.color(at: 0.5) < EdgeGlow.Coloring.even.color(at: 0.5))
        #expect(EdgeGlow.Coloring.late.color(at: 1) == 1)
    }
}
