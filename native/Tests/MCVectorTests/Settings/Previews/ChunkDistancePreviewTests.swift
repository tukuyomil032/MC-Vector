// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("ChunkDistancePreview")
struct ChunkDistancePreviewTests {
    @Test func theMapReachesOneChunkPastTheLargerDistance() {
        #expect(ChunkDistancePreview.radius(view: 10, simulation: 6) == 11)
        #expect(ChunkDistancePreview.radius(view: 4, simulation: 12) == 13)
    }

    @Test func tinyDistancesStillShowThreeChunksOut() {
        #expect(ChunkDistancePreview.radius(view: 0, simulation: 1) == 3)
    }

    @Test func theMapStopsAtThirtyTwoChunksOut() {
        #expect(ChunkDistancePreview.radius(view: 32, simulation: 10) == 33)
        #expect(ChunkDistancePreview.radius(view: 99, simulation: 99) == 33)
    }

    @Test func theMiddleChunkIsSimulated() {
        #expect(ChunkDistancePreview.zone(row: 5, column: 5, radius: 5, view: 3, simulation: 1) == .simulated)
    }

    @Test func distancesAreSquareRings() {
        let zone = { (row: Int, column: Int) in
            ChunkDistancePreview.zone(row: row, column: column, radius: 5, view: 3, simulation: 1)
        }
        // One chunk out, even diagonally, is simulated.
        #expect(zone(4, 4) == .simulated)
        #expect(zone(6, 5) == .simulated)
        // Two and three out are only visible.
        #expect(zone(3, 5) == .visible)
        #expect(zone(8, 8) == .visible)
        // Four out is outside the view distance.
        #expect(zone(1, 5) == .outside)
        #expect(zone(5, 9) == .outside)
    }

    @Test func aSimulationDistanceAboveTheViewSimulatesEverythingVisible() {
        #expect(ChunkDistancePreview.zone(row: 0, column: 0, radius: 6, view: 2, simulation: 6) == .simulated)
    }
}
