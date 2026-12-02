// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("EditorTextPreview")
struct EditorTextPreviewTests {
    @Test func trueIsABooleanAndWholeNumbersAreNumbers() {
        #expect(EditorTextPreview.valueToken("true") == "boolean")
        #expect(EditorTextPreview.valueToken("20") == "number")
        #expect(EditorTextPreview.valueToken("0") == "number")
        #expect(EditorTextPreview.valueToken("-1") == "number")
    }

    @Test func otherValuesAreStrings() {
        #expect(EditorTextPreview.valueToken("A Minecraft Server") == "string")
        #expect(EditorTextPreview.valueToken("1.5") == "string")
        #expect(EditorTextPreview.valueToken("") == "string")
    }

    @Test func eachSpaceIsOneDotBetweenPieces() {
        #expect(EditorTextPreview.segments(of: "a b") == ["a", "b"])
        #expect(EditorTextPreview.segments(of: "a  b") == ["a", "", "b"])
        #expect(EditorTextPreview.segments(of: " a") == ["", "a"])
        #expect(EditorTextPreview.segments(of: "a ") == ["a", ""])
    }

    @Test func aValueWithoutSpacesIsOnePiece() {
        #expect(EditorTextPreview.segments(of: "motd") == ["motd"])
        #expect(EditorTextPreview.segments(of: "") == [""])
    }

    @Test func theWrappingSampleHasNineWordsAndOneDotForEachSpace() {
        let sample = "Download our pack for custom textures, sounds and menus"
        let pieces = EditorTextPreview.segments(of: sample)
        #expect(pieces.count == 9)
        #expect(pieces.count - 1 == sample.filter { $0 == " " }.count)
    }
}
