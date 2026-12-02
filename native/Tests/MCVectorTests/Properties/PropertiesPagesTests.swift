// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// One server.properties row's choices (PropertyRow in PropertiesPages.swift).
@Suite("PropertiesPages")
struct PropertiesPagesTests {
    @Test func aListedValueKeepsTheListAsIs() {
        #expect(PropertyRow.choices(["a", "b"], current: "b") == ["a", "b"])
        #expect(PropertyRow.choices(["a", "b"], current: "") == ["a", "b"])
    }

    @Test func aValueFromTheFileThatIsNotListedStaysChoosable() {
        #expect(PropertyRow.choices(["a", "b"], current: "custom") == ["a", "b", "custom"])
        #expect(PropertyRow.choices([], current: "x") == ["x"])
    }

    @Test func unknownOptionsShowAsWritten() {
        // The test bundle has no strings, so every lookup misses like an unknown option would.
        #expect(PropertyRow.choiceTitle("modded-mode", key: "gamemode") == "modded-mode")
    }

    @Test func everyPicturedOptionIsTranslated() {
        for mode in ["survival", "creative", "adventure", "spectator"] {
            #expect(StringCatalog.entries["properties.gameMode.options.\(mode)"] != nil, "\(mode)")
        }
        for difficulty in ["peaceful", "easy", "normal", "hard"] {
            #expect(StringCatalog.entries["properties.difficulty.options.\(difficulty)"] != nil, "\(difficulty)")
        }
    }
}
