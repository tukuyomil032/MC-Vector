// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@Suite("Tour layout")
struct TourLayoutTests {
    @Test(
        "A page fits every Mac's screen, below the menu bar and above the Dock",
        arguments: [
            CGSize(width: 1_280, height: 700), CGSize(width: 1_440, height: 790), CGSize(width: 1_680, height: 930),
            CGSize(width: 2_560, height: 1_330),
        ])
    func fits(_ size: CGSize) {
        let layout = TourLayout(in: size)
        #expect(layout.top >= 0)
        #expect(layout.top + TourLayout.height * layout.unit <= size.height + 0.5)
        #expect(layout.heroSize.width < size.width)
    }

    @Test("The loop keeps the shape it was recorded in")
    func shape() {
        let layout = TourLayout(in: CGSize(width: 1_300, height: 640))
        let ratio = TourLayout.film.width / TourLayout.film.height
        #expect(abs(layout.heroSize.width / layout.heroSize.height - ratio) < 0.001)
    }
}
