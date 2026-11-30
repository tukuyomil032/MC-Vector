// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("MemoryBar")
struct MemoryBarTests {
    @Test func theShareIsTheServersPartOfTheMac() {
        #expect(MemoryBar.fraction(4_096, of: 16_384) == 0.25)
    }

    @Test func theShareNeverPassesTheWholeMac() {
        #expect(MemoryBar.fraction(64_000, of: 16_384) == 1)
    }

    @Test func anUnknownTotalCountsAsOneMegabyte() {
        #expect(MemoryBar.fraction(0, of: 0) == 0)
        #expect(MemoryBar.fraction(10, of: 0) == 1)
    }

    @Test func pastThreeQuartersIsTight() {
        #expect(!MemoryBar.isTight(0.75))
        #expect(MemoryBar.isTight(0.7501))
    }

    @Test func gigabytesShowAtMostOneDecimal() {
        #expect(MemoryBar.gigabytes(4_096, language: "en") == "4")
        #expect(MemoryBar.gigabytes(1_536, language: "en") == "1.5")
        #expect(MemoryBar.gigabytes(1_100, language: "en") == "1.1")
        #expect(MemoryBar.gigabytes(16_384 * 1.004, language: "en") == "16.1")
    }

    @Test func gigabytesFollowTheLanguagesSeparators() {
        #expect(MemoryBar.gigabytes(1_536_000, language: "en") == "1,500")
        #expect(MemoryBar.gigabytes(1_536_000, language: "ja") == "1,500")
    }
}
