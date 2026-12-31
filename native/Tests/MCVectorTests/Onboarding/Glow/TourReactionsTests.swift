// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@MainActor
struct TourReactionsTests {
    @Test func onlyTheLastPageHasTheRunAndNotWithReduceMotion() {
        #expect(TourPage.allCases.filter { TourReactions.merges(on: $0, reduceMotion: false) } == [.ready])
        #expect(!TourReactions.merges(on: .ready, reduceMotion: true))
    }
}
