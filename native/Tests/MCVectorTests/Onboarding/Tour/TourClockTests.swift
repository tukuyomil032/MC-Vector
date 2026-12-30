// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite struct TourClockTests {
    private let start = Date(timeIntervalSinceReferenceDate: 1_000)
    private func after(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }

    @Test func pausingKeepsThePlace() {
        var clock = TourClock(duration: 10)
        #expect(clock.time(at: after(3)) == 0)
        clock.play(at: start)
        clock.pause(at: after(3))
        #expect(clock.time(at: after(60)) == 3)
        clock.play(at: after(60))
        #expect(clock.time(at: after(62)) == 5)
    }

    @Test func itStopsAtTheEndAndPlaysAgainFromTheStart() {
        var clock = TourClock(duration: 10)
        clock.play(at: start)
        #expect(clock.time(at: after(40)) == 10)
        #expect(clock.hasEnded(at: after(40)))
        clock.play(at: after(40))
        #expect(clock.time(at: after(41)) == 1)
    }

    @Test func seekingStaysInsideAndKeepsPlaying() {
        var clock = TourClock(duration: 10)
        clock.seek(to: 99, at: start)
        #expect(clock.time(at: start) == 10)
        clock.seek(to: -1, at: start)
        clock.play(at: start)
        clock.seek(to: 4, at: after(1))
        #expect(clock.time(at: after(3)) == 6)
    }

    @Test func changingTheSpeedDoesNotJump() {
        var clock = TourClock(duration: 10)
        clock.play(at: start)
        clock.setRate(0.5, at: after(4))
        #expect(clock.time(at: after(4)) == 4)
        #expect(clock.time(at: after(6)) == 5)
    }

    @Test func skippingShowsTheLastPicture() {
        var clock = TourClock(duration: 10)
        clock.play(at: start)
        clock.skip()
        #expect(clock.time(at: after(1)) == 10)
        #expect(!clock.isPlaying)
    }
}
