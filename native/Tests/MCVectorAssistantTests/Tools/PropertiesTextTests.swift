// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

struct PropertiesTextTests {
    private let sample = "#Minecraft server properties\nmax-players=20\nmotd=Hello\n\n# keep me\npvp=true\n"

    @Test func changesExistingKeysInPlaceAndKeepsComments() {
        let result = PropertiesText.apply(["max-players": "30", "pvp": "false"], to: sample)
        #expect(result == "#Minecraft server properties\nmax-players=30\nmotd=Hello\n\n# keep me\npvp=false\n")
    }

    @Test func appendsNewKeysInSortedOrderBeforeTheTrailingNewline() {
        let result = PropertiesText.apply(["zzz": "1", "difficulty": "hard"], to: "motd=Hi\n")
        #expect(result == "motd=Hi\ndifficulty=hard\nzzz=1\n")
    }

    @Test func handlesFilesWithoutATrailingNewlineAndEmptyFiles() {
        #expect(PropertiesText.apply(["a": "1"], to: "motd=Hi") == "motd=Hi\na=1")
        #expect(PropertiesText.apply(["a": "1"], to: "") == "a=1\n")
    }

    @Test func matchesKeysWithSpacesColonsAndWindowsLineEndings() {
        let result = PropertiesText.apply(["motd": "New", "pvp": "false"], to: "motd = Old\r\npvp: true\r\n")
        #expect(result == "motd=New\r\npvp=false\r\n")
    }

    @Test func commentedOutKeysAreNotTreatedAsSettings() {
        #expect(PropertiesText.apply(["pvp": "false"], to: "#pvp=true\n") == "#pvp=true\npvp=false\n")
    }

    @Test func validationRejectsUnsafeKeysAndMultilineValues() throws {
        try PropertiesText.validate(changes: ["max-players": "20", "level-name": "world"])
        for bad in ["", "a b", "a=b", "#x", "a:b"] {
            #expect(throws: ToolArgumentError.self, "\(bad)") { try PropertiesText.validate(changes: [bad: "1"]) }
        }
        #expect(throws: ToolArgumentError.self) { try PropertiesText.validate(changes: ["motd": "a\nb=c"]) }
    }
}
