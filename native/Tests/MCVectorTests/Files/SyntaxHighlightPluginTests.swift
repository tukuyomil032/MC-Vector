// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("SyntaxHighlightPlugin", .serialized)
@MainActor
struct SyntaxHighlightPluginTests {
    private func palette(tokens: [String: ThemeColor]) -> EditorTheme.Palette {
        EditorTheme.Palette(
            background: .system("textBackgroundColor"), foreground: .system("textColor"),
            selection: .system("selectedTextBackgroundColor"),
            currentLine: .system("unemphasizedSelectedContentBackgroundColor"),
            lineNumber: .system("secondaryLabelColor"), cursor: .system("textInsertionPointColor"),
            faint: .system("tertiaryLabelColor"), tokens: tokens)
    }

    @Test func tokenColorsUseTheLongestMatchingPrefixAndFieldAlias() {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "syntax-restore-\(UUID().uuidString)") }
        let broad = ThemeColor.rgb(red: 1, green: 0, blue: 0, alpha: 1)
        let specific = ThemeColor.rgb(red: 0, green: 0, blue: 1, alpha: 1)
        let property = ThemeColor.rgb(red: 0, green: 1, blue: 0, alpha: 1)
        EditorStyle.apply(
            palette(tokens: ["string": broad, "string.special": specific, "property": property]),
            key: "syntax-prefix-\(UUID().uuidString)")

        #expect(EditorStyle.color(forToken: "string.quoted")?.isEqual(broad.nsColor) == true)
        #expect(EditorStyle.color(forToken: "string.special.key")?.isEqual(specific.nsColor) == true)
        #expect(EditorStyle.color(forToken: "field")?.isEqual(property.nsColor) == true)
        #expect(EditorStyle.color(forToken: "unknown") == nil)
    }

    @Test func applyingTheSameKeyDoesNotReplaceTheCurrentPalette() {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "syntax-restore-\(UUID().uuidString)") }
        let first = ThemeColor.rgb(red: 1, green: 0, blue: 0, alpha: 1)
        let second = ThemeColor.rgb(red: 0, green: 0, blue: 1, alpha: 1)
        let key = "syntax-stable-key-\(UUID().uuidString)"
        EditorStyle.apply(palette(tokens: ["comment": first]), key: key)

        let firstColor = EditorStyle.color(forToken: "comment")
        EditorStyle.apply(palette(tokens: ["comment": second]), key: key)

        #expect(EditorStyle.color(forToken: "comment")?.isEqual(firstColor) == true)
    }
}
