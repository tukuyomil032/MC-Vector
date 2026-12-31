// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct TourGlowMotionTests {
    /// Quick presses, a change of a setting between them and a merge that was announced early.
    private static let pulses = [
        TourGlowPulse(event: .setting, start: 1), TourGlowPulse(event: .next, start: 1.2),
        TourGlowPulse(event: .next, start: 1.35), TourGlowPulse(event: .back, start: 1.5),
        TourGlowPulse(event: .merge, start: 3),
    ]

    @Test(arguments: TourGlowStyle.allCases) func neverJumps(style: TourGlowStyle) {
        let step = 1.0 / 240
        var last = TourGlowMotion.look(style, at: 0, pulses: Self.pulses)
        for index in 1...2400 {
            let look = TourGlowMotion.look(style, at: Double(index) * step, pulses: Self.pulses)
            #expect(abs(look.reach - last.reach) < 4)
            #expect(abs(look.flame - last.flame) < 0.6)
            #expect(abs(look.width - last.width) < 0.8)
            last = look
        }
    }

    @Test(arguments: TourGlowStyle.allCases) func isAsBeforeOnceItIsOver(style: TourGlowStyle) {
        let after = 3 + TourGlowMotion.memory
        #expect(TourGlowMotion.look(style, at: after, pulses: Self.pulses) == TourGlowMotion.look(style, at: after))
    }

    @Test func aMergeIsTheLargestAnswer() {
        let highest = { (event: TourGlowEvent) in
            (0...200).map {
                TourGlowMotion.look(.bulge, at: Double($0) / 50, pulses: [TourGlowPulse(event: event, start: 1)]).flame
            }.max() ?? 0
        }
        #expect(highest(.setting) < highest(.next))
        #expect(highest(.next) < highest(.merge))
    }

    @Test func aMergeBuildsUpBeforeItsMoment() {
        #expect(TourGlowMotion.merge(-TourGlowMotion.buildUp) == 0)
        #expect(TourGlowMotion.merge(-0.3) > 0)
        #expect(TourGlowMotion.merge(-0.3) < TourGlowMotion.merge(0.12))
    }

    @Test func onlyAChangeOfPagePaintsTheEdge() {
        let spot = { (pulses: [TourGlowPulse]) in TourGlowMotion.look(.lap, at: 0.5, pulses: pulses).spot }
        let next = TourGlowPulse(event: .next, start: 0)
        #expect(spot([TourGlowPulse(event: .merge, start: 0)]) == nil)
        #expect(spot([next]) != nil)
        #expect(spot([next, TourGlowPulse(event: .setting, start: 0.3)]) == spot([next]))
    }

    @Test func theWaveCrossesTheWayThePagesGo() throws {
        let center = { (event: TourGlowEvent, time: Double) -> Double? in
            let look = TourGlowMotion.look(.flow, at: time, pulses: [TourGlowPulse(event: event, start: 0)])
            guard case .band(let center) = look.spot else { return nil }
            return center
        }
        #expect(try #require(center(.next, 0.2)) > #require(center(.next, 0.7)))
        #expect(try #require(center(.back, 0.2)) < #require(center(.back, 0.7)))
        #expect(center(.next, TourGlowMotion.sweep) == nil)
    }
}
