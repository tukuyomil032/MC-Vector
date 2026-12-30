// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@MainActor
@Suite("Tour icons")
struct TourIconsTests {
    @Test("The four marks end upright, evenly spaced around the middle and inside the page")
    func row() {
        let places = (0..<4).map { TourMarks.place($0, of: 4, at: .row) }
        #expect(places.allSatisfy { $0.angle == 0 && $0.offset.height == 0 })
        let gaps = zip(places, places.dropFirst()).map { $1.offset.width - $0.offset.width }
        #expect(Set(gaps).count == 1)
        #expect(places.map(\.offset.width).reduce(0, +) == 0)
        #expect(places.allSatisfy { abs($0.offset.width) < TourLayout.hero.width / 2 })
    }

    @Test("In the arc the outer marks hang lower and lean outward")
    func arc() {
        let places = (0..<4).map { TourMarks.place($0, of: 4, at: .arc) }
        #expect(places[0].offset.height > places[1].offset.height)
        #expect(places[0].angle < 0 && places[3].angle > 0)
        #expect(places[0].offset.width == -places[3].offset.width)
    }

    @Test("The pieces of the last page come from outside, stand on a ring and meet in the middle")
    func gathering() {
        for index in 0..<7 {
            func distance(_ stage: TourGathering.Stage) -> CGFloat {
                let place = TourGathering.place(index, of: 7, at: stage)
                return hypot(place.width, place.height)
            }
            #expect(distance(.outside) > distance(.ring))
            #expect(distance(.ring) > 100)
            #expect(distance(.together) == 0)
        }
    }
}
