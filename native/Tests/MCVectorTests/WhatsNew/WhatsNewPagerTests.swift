// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("What's new: pages")
struct WhatsNewPagerTests {
    @Test func goesToTheLastFeatureAndNoFurther() {
        var pager = WhatsNewPager(count: 3)
        let moves = [pager.advance(), pager.advance(), pager.advance()]
        #expect(moves == [true, true, false])
        #expect(pager.index == 2)
        #expect(pager.isLast)
    }

    @Test func goesBackToTheFirstAndNoFurther() {
        var pager = WhatsNewPager(count: 2)
        _ = pager.advance()
        pager.goBack()
        pager.goBack()
        #expect(pager.index == 0)
        #expect(pager.isFirst)
    }

    @Test func aSingleFeatureIsFirstAndLast() {
        var pager = WhatsNewPager(count: 1)
        let moved = pager.advance()
        #expect(pager.isFirst && pager.isLast && !moved)
    }
}
