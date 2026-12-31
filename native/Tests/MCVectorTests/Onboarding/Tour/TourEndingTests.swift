// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("The tour's ending")
struct TourEndingTests {
    private let landing = TourLanding(
        icon: CGRect(x: 900, y: 260, width: 112, height: 112), window: CGRect(x: 500, y: 150, width: 900, height: 680))
    private var ending: TourEnding { TourEnding(from: CGPoint(x: 840, y: 300), size: 250, to: landing) }
    private var moments: [Double] { Array(stride(from: 0, through: TourEnding.duration, by: 1.0 / 240)) }

    @Test("It starts as the page's icon")
    func start() {
        #expect(ending.pose(at: 0) == .init(center: CGPoint(x: 840, y: 300), size: 250))
        #expect(ending.pose(at: -1) == ending.pose(at: 0))
    }

    @Test("It is there in full before it moves, so that two different icons never show")
    func handsOver() {
        #expect(TourEnding.presence(at: -TourEnding.handOver) == 0)
        #expect(TourEnding.presence(at: 0) == 1)
        for time in stride(from: -TourEnding.handOver, through: 0, by: 0.01) {
            #expect(ending.pose(at: time) == ending.pose(at: 0))
        }
    }

    @Test("It ends exactly on the icon of the About page")
    func end() {
        let expected = TourEnding.Pose(center: CGPoint(x: 956, y: 316), size: 112, landed: 1)
        #expect(ending.pose(at: TourEnding.duration) == expected)
        #expect(ending.pose(at: 60) == expected)
    }

    @Test("It never jumps from one place, size or shape to another")
    func isContinuous() {
        let poses = moments.map(ending.pose(at:))
        for (last, next) in zip(poses, poses.dropFirst()) {
            #expect(hypot(next.center.x - last.center.x, next.center.y - last.center.y) < 20)
            #expect(abs(next.size - last.size) < 2)
            #expect(abs(next.stretch.height - last.stretch.height) < 0.03)
            #expect(abs(next.lean - last.lean) < 0.5)
        }
    }

    @Test("It bounces off both lower corners of the Settings window")
    func bounces() {
        let centers = moments.map { ending.pose(at: $0).center }
        #expect(centers.contains { $0.x < 640 && $0.y > 700 })
        #expect(centers.contains { $0.x > 1_260 && $0.y > 700 })
        #expect(centers.allSatisfy { landing.window.insetBy(dx: 0, dy: -160).contains($0) })
    }

    @Test("It gets smaller, never larger")
    func shrinks() {
        let sizes = moments.map { ending.pose(at: $0).size }
        #expect(zip(sizes, sizes.dropFirst()).allSatisfy { $0 >= $1 })
    }

    @Test("A window high up on the screen leaves the jumps well defined")
    func staysDefinedNearTheTop() {
        let high = TourLanding(
            icon: CGRect(x: 400, y: 45, width: 112, height: 112), window: CGRect(x: 0, y: 0, width: 900, height: 600))
        let ending = TourEnding(from: CGPoint(x: 700, y: 60), size: 250, to: high)
        for time in moments {
            let center = ending.pose(at: time).center
            #expect(center.x.isFinite && center.y.isFinite)
        }
    }

    @Test("AppKit's coordinates are turned upside down")
    func flips() {
        let landing = TourLanding(
            icon: CGRect(x: 300, y: 700, width: 112, height: 112),
            window: CGRect(x: 200, y: 200, width: 900, height: 680),
            stage: CGRect(x: 100, y: 0, width: 1_600, height: 1_000))
        #expect(landing.icon == CGRect(x: 200, y: 188, width: 112, height: 112))
        #expect(landing.window == CGRect(x: 100, y: 120, width: 900, height: 680))
        #expect(landing.offset(by: CGPoint(x: 0, y: 33)).icon.minY == 155)
    }
}
