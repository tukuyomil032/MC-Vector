// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("ProxyGuidePlayback")
struct ProxyGuidePlaybackTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)
    private func after(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    private func close(_ value: Double, _ expected: Double) -> Bool { abs(value - expected) < 0.0001 }

    @Test func aSceneRestsAndStartsAgain() {
        var playback = ProxyGuidePlayback()
        playback.go(to: .connect, at: start)
        let duration = ProxyGuideScene.connect.duration
        #expect(ProxyGuidePlayback.rest == 3.5)
        #expect(close(playback.time(at: after(1)), 1))
        #expect(playback.time(at: after(duration + 2)) == duration)
        #expect(close(playback.time(at: after(duration + 3.5 + 1)), ProxyGuideScene.connect.repeatStart + 1))
    }

    @Test func theEndTurnsIntoTheStartAtTheEndOfTheRest() {
        var playback = ProxyGuidePlayback()
        playback.go(to: .connect, at: start)
        let cycle = ProxyGuideScene.connect.duration + ProxyGuidePlayback.rest
        #expect(playback.rewound(at: after(cycle - 1)) == 0)
        #expect(close(playback.rewound(at: after(cycle - 0.25)), 0.5))
        #expect(playback.rewound(at: after(cycle + 0.1)) == 0)
    }

    @Test func aPauseHoldsThePictureAndPlayGoesOn() {
        var playback = ProxyGuidePlayback()
        playback.go(to: .join, at: start)
        playback.pause(at: after(2))
        #expect(!playback.isPlaying)
        #expect(close(playback.time(at: after(60)), 2))
        playback.play(at: after(60))
        #expect(close(playback.time(at: after(61)), 3))
    }

    @Test func anotherSceneStartsFromItsBeginning() {
        var playback = ProxyGuidePlayback()
        playback.go(to: .overview, at: start)
        playback.go(to: .entrance, at: after(3))
        #expect(playback.scene == .entrance)
        #expect(playback.time(at: after(3)) == 0)
    }

    @Test func aStillPictureStays() {
        var playback = ProxyGuidePlayback()
        playback.rest(on: .protect, at: 99)
        #expect(!playback.isPlaying)
        #expect(playback.time(at: after(5)) == ProxyGuideScene.protect.duration)
    }
}
