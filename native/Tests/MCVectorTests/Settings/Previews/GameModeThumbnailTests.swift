// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// DifficultyThumbnail lives in GameModeThumbnail.swift.
@Suite("GameModeThumbnail")
struct GameModeThumbnailTests {
    @Test(arguments: [("peaceful", 0), ("easy", 1), ("normal", 2), ("hard", 3), ("", 0), ("HARD", 0)])
    func creepersGrowWithTheDifficulty(difficulty: String, count: Int) {
        #expect(DifficultyThumbnail.creepers(difficulty) == count)
    }
}
