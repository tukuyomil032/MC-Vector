// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@MainActor
@Suite("Tour providers")
struct TourProvidersTests {
    @Test(
        "A dragged model takes the next place once it covers half of its neighbor",
        arguments: [(0.0, 0), (80, 0), (90, 1), (168, 1), (260, 2), (-80, 0), (-90, -1)])
    func places(distance: Double, places: Int) {
        #expect(TourModelOrder.places(for: distance) == places)
    }
}
