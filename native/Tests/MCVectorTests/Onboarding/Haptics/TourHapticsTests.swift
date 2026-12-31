// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@MainActor
struct TourHapticsTests {
    @Test func theRunGetsFasterAndEndsInTheMerge() {
        let score = TourHapticScore()
        let taps = score.gathering
        #expect(taps.count == score.gatheringTaps + 1)
        #expect(taps.last == TourHapticTap(time: TourHapticScore.gatheringDuration, kind: .levelChange))
        let gaps = zip(taps, taps.dropFirst()).map { $1.time - $0.time }
        #expect(zip(gaps, gaps.dropFirst()).allSatisfy { $0 > $1 })
    }

    @Test func theLastPageLeadsUpToTheMergedIcon() {
        let score = TourHapticScore()
        #expect(score.arrival(merges: false).count == 1)
        #expect(score.arrival(merges: true).last?.time == TourGathering.merge)
    }

    /// The taps come exactly when the drawn icon touches the ground.
    @Test func landsWithTheIcon() {
        let landing = TourLanding(
            icon: CGRect(x: 500, y: 300, width: 80, height: 80), window: CGRect(x: 200, y: 200, width: 700, height: 500)
        )
        let ending = TourEnding(from: CGPoint(x: 600, y: 250), size: 250, to: landing)
        for time in TourEnding.landings {
            #expect(ending.pose(at: time - 0.02).center.y < ending.pose(at: time + 0.001).center.y)
        }
        #expect(TourHapticScore().flight.count == TourEnding.hops * 2 + 1)
        #expect((TourHapticScore().flight.last?.time ?? 9) < TourEnding.duration)
    }

    /// One tap a run: with the whole suite on the main thread, a second one could be due already.
    @Test func playsAndStops() async throws {
        var played: [TourHapticKind] = []
        let haptics = TourHaptics { played.append($0) }
        haptics.play([TourHapticTap(time: 0.01, kind: .generic)])
        for _ in 0..<1000 where played.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(played == [.generic])

        haptics.play([TourHapticTap(time: 0.05, kind: .levelChange)])
        haptics.stop()
        try await Task.sleep(for: .milliseconds(120))
        #expect(played == [.generic])
    }

    @Test func leavesOutWhatIsOverdue() {
        let taps = [0.1, 0.2, 0.3].map { TourHapticTap(time: $0, kind: .alignment) }
        let played = { (elapsed: Double) in taps.indices.filter { !TourHaptics.isOverdue($0, in: taps, at: elapsed) } }
        #expect(played(0.1) == [0, 1, 2])
        #expect(played(0.25) == [1, 2])
        #expect(played(5) == [2])
    }

    @Test func aTapUsesTheChosenKind() {
        var played: [TourHapticKind] = []
        let haptics = TourHaptics { played.append($0) }
        haptics.score.kinds[.setting] = .generic
        haptics.tap(.setting)
        #expect(played == [.generic])
    }
}
