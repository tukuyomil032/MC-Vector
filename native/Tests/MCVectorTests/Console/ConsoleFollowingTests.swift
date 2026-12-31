// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@Suite("ConsoleFollowing")
struct ConsoleFollowingTests {
    private func place(height: CGFloat, top: CGFloat) -> ConsoleFollowing.Place {
        .init(contentHeight: height, top: top, bottom: top + 468)
    }

    /// The numbers of a real Paper start: 150 pt of new lines arrived at once.
    @Test func aBurstOfLinesKeepsFollowing() {
        #expect(ConsoleFollowing.follows(true, from: place(height: 670, top: 196), to: place(height: 814, top: 196)))
    }

    @Test func scrollingUpStopsFollowing() {
        #expect(
            !ConsoleFollowing.follows(true, from: place(height: 2000, top: 1420), to: place(height: 2000, top: 1400)))
    }

    /// The scroll view no longer keeps the end in view from there, so "jump to latest" must show.
    @Test func aShortWayUpStopsFollowing() {
        #expect(
            !ConsoleFollowing.follows(true, from: place(height: 2000, top: 1532), to: place(height: 2000, top: 1450)))
    }

    @Test func aPointOrTwoOffTheEndStillFollows() {
        #expect(
            ConsoleFollowing.follows(true, from: place(height: 2000, top: 1532), to: place(height: 2000, top: 1530)))
    }

    @Test func newLinesDoNotPullBackWhoeverScrolledUp() {
        #expect(
            !ConsoleFollowing.follows(false, from: place(height: 2000, top: 900), to: place(height: 2200, top: 900)))
    }

    @Test func comingBackToTheEndFollowsAgain() {
        #expect(
            ConsoleFollowing.follows(false, from: place(height: 2000, top: 1300), to: place(height: 2000, top: 1532)))
    }

    @Test func aJumpGoesOnUntilItHoldsOrTheReaderScrolls() {
        #expect(ConsoleFollowing.jumpsAgain(follows: false, isPositionedByUser: false))
        #expect(!ConsoleFollowing.jumpsAgain(follows: true, isPositionedByUser: false))
        #expect(!ConsoleFollowing.jumpsAgain(follows: false, isPositionedByUser: true))
    }
}
