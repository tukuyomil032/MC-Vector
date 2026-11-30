// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

struct GlassBlobsTests {
    @Test func rectanglesRoundTripInInputOrder() {
        let input = [CGRect(x: 1, y: 2, width: 30, height: 40), CGRect(x: -4, y: 5, width: 6, height: 7)]
        #expect(BlobRects(input).rects == input)
    }

    @Test func emptyValuesProduceTheAdditiveIdentity() {
        #expect(BlobRects.zero.values.isEmpty)
        #expect(BlobRects.zero.rects.isEmpty)
        #expect(BlobRects.zero.magnitudeSquared == 0)
    }

    @Test func arithmeticPadsUnequalValueCountsWithZero() {
        let short = BlobRects(values: [1, 2, 3, 4])
        let long = BlobRects(values: [10, 20, 30, 40, 50, 60])
        #expect((short + long).values == [11, 22, 33, 44, 50, 60])
        #expect((long - short).values == [9, 18, 27, 36, 50, 60])
    }

    @Test func scaleAndMagnitudeUseEveryComponent() {
        var rects = BlobRects(values: [3, 4])
        rects.scale(by: 0.5)
        #expect(rects.values == [1.5, 2])
        #expect(rects.magnitudeSquared == 6.25)
    }

    @Test func trailingIncompleteRectangleIsIgnored() {
        #expect(BlobRects(values: [1, 2, 3]).rects.isEmpty)
        #expect(BlobRects(values: [1, 2, 3, 4, 5]).rects == [CGRect(x: 1, y: 2, width: 3, height: 4)])
    }
}
