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

    private func row(_ name: String, folder: Bool) -> FileRow {
        Fixtures.row(name, directory: folder)
    }

    @Test func onlyAFolderUnderTheDragDents() {
        #expect(FilesIconGridView.dentedFolder(nil, row: row("world", folder: true), isTargeted: true) == "world")
        #expect(FilesIconGridView.dentedFolder(nil, row: row("a.txt", folder: false), isTargeted: true) == nil)
        #expect(FilesIconGridView.dentedFolder("world", row: row("world", folder: true), isTargeted: false) == nil)
    }

    @Test func leavingOneFolderKeepsTheNextOnesDent() {
        // Entering "logs" can arrive before leaving "world".
        let next = FilesIconGridView.dentedFolder("world", row: row("logs", folder: true), isTargeted: true)
        #expect(FilesIconGridView.dentedFolder(next, row: row("world", folder: true), isTargeted: false) == "logs")
    }
}
