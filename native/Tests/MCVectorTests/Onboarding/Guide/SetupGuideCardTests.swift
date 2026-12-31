// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

/// What the guide's card offers, and where it goes.
@Suite("Setup guide card")
struct SetupGuideCardTests {
    private let card = CGSize(width: 290, height: 150)
    private let bounds = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    private let window = CGRect(x: 200, y: 100, width: 1200, height: 800)

    private func content(_ step: SetupGuide.Step, canPressStart: Bool = true) -> GuideCardContent? {
        GuideCardContent(step: step, canPressStart: canPressStart, address: "localhost:25565")
    }

    private func origin(around hole: CGRect?) -> CGPoint {
        GuideCardPlacement.origin(of: card, around: hole, in: bounds, window: window)
    }

    @Test func aStepWithAButtonInTheAppHasNoneOnItsCard() {
        #expect(content(.add)?.action == nil)
        #expect(content(.start)?.action == nil)
        #expect(content(.start, canPressStart: false)?.action == .startServer)
        #expect(content(.creating) == nil)
    }

    @Test func onlyTheLastCardHasTheAddressAndOneWayOut() {
        #expect(content(.join)?.address == "localhost:25565")
        #expect(content(.join)?.canEnd == false)
        #expect(content(.join)?.action == .end)
        #expect(content(.done)?.address == nil)
        #expect(content(.done)?.canEnd == true)
    }

    @Test func itGoesBesideTheControl() {
        let hole = CGRect(x: 210, y: 850, width: 200, height: 40)
        let place = origin(around: hole)
        #expect(place.x == hole.maxX + 14)
        #expect(!CGRect(origin: place, size: card).intersects(hole))
    }

    @Test func atTheRightEdgeItGoesBelow() {
        let hole = CGRect(x: 1500, y: 20, width: 60, height: 40)
        let place = origin(around: hole)
        #expect(place.y == hole.maxY + 14)
        #expect(bounds.contains(CGRect(origin: place, size: card)))
    }

    @Test func itNeverCoversTheControlNorLeavesTheScreen() {
        for left in stride(from: CGFloat(0), through: 1500, by: 100) {
            for top in stride(from: CGFloat(0), through: 950, by: 50) {
                let hole = CGRect(x: left, y: top, width: 100, height: 40)
                let place = CGRect(origin: origin(around: hole), size: card)
                #expect(!place.intersects(hole), "\(hole)")
                #expect(bounds.contains(place), "\(hole)")
            }
        }
    }

    @Test func withoutAControlItStaysInsideTheWindow() {
        #expect(window.contains(CGRect(origin: origin(around: nil), size: card)))
    }
}
