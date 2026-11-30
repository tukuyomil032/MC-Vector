// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@Suite("FilesIconGridView")
struct FilesIconGridViewTests {
    @Test func tilesAreTheIconPlusRoomForTheName() {
        #expect(FilesIconGridView.tileWidth(iconSize: 64) == 108)
    }

    @Test(arguments: [(CGFloat(1_000), 64.0, 8), (500, 64, 4), (140, 64, 1), (0, 64, 1), (1_000, 128, 5)])
    func tilesFillTheWidthWithAtLeastOne(width: CGFloat, iconSize: Double, columns: Int) {
        #expect(FilesIconGridView.columnCount(width: width, iconSize: iconSize) == columns)
    }

    @Test func biggerIconsMeanFewerColumns() {
        let small = FilesIconGridView.columnCount(width: 900, iconSize: 48)
        let large = FilesIconGridView.columnCount(width: 900, iconSize: 128)
        #expect(small > large)
    }
}
