// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("IniHighlightPlugin", .serialized)
@MainActor
struct IniHighlightPluginTests {
    private func parts(_ value: String) -> [(NSColor, NSRange)] {
        let text = value as NSString
        return IniHighlighter.parts(of: text, line: NSRange(location: 0, length: text.length))
    }

    private func palette(tokens: [String: ThemeColor]) -> EditorTheme.Palette {
        EditorTheme.Palette(
            background: .system("textBackgroundColor"), foreground: .system("textColor"),
            selection: .system("selectedTextBackgroundColor"),
            currentLine: .system("unemphasizedSelectedContentBackgroundColor"),
            lineNumber: .system("secondaryLabelColor"), cursor: .system("textInsertionPointColor"),
            faint: .system("tertiaryLabelColor"), tokens: tokens)
    }

    @Test(arguments: ["#comment", "!comment", ";comment"])
    func commentMarkersColorTheNonWhitespaceRemainder(marker: String) {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "ini-restore-\(UUID().uuidString)") }
        let comment = ThemeColor.rgb(red: 1, green: 0, blue: 0, alpha: 1)
        EditorStyle.apply(palette(tokens: ["comment": comment]), key: "ini-comment-\(UUID().uuidString)")

        let line = " \t\(marker) text"
        let result = parts(line)

        #expect(result.count == 1)
        #expect(result[0].1 == NSRange(location: 2, length: (line as NSString).length - 2))
        #expect(result[0].0.isEqual(comment.nsColor))
    }

    @Test func sectionLinesColorTheWholeRemainderAfterIndentation() {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "ini-restore-\(UUID().uuidString)") }
        let section = ThemeColor.rgb(red: 0, green: 1, blue: 0, alpha: 1)
        EditorStyle.apply(palette(tokens: ["ini.section": section]), key: "ini-section-\(UUID().uuidString)")
        let line = "  [server.properties]"

        let result = parts(line)

        #expect(result.count == 1)
        #expect(result[0].1 == NSRange(location: 2, length: (line as NSString).length - 2))
        #expect(result[0].0.isEqual(section.nsColor))
    }

    @Test(arguments: [("key=value", 3), ("  key: value: later", 5)])
    func firstEqualsOrColonSeparatesKeyFromValue(line: String, separatorLocation: Int) {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "ini-restore-\(UUID().uuidString)") }
        let key = ThemeColor.rgb(red: 0, green: 0, blue: 1, alpha: 1)
        let separator = ThemeColor.rgb(red: 1, green: 0, blue: 1, alpha: 1)
        EditorStyle.apply(
            palette(tokens: ["ini.key": key, "ini.separator": separator]), key: "ini-key-\(UUID().uuidString)")
        let leading = line.hasPrefix("  ") ? 2 : 0

        let result = parts(line)

        #expect(result.count == 2)
        #expect(result[0].1 == NSRange(location: leading, length: separatorLocation - leading))
        #expect(result[1].1 == NSRange(location: separatorLocation, length: 1))
        #expect(result[0].0.isEqual(key.nsColor))
        #expect(result[1].0.isEqual(separator.nsColor))
    }

    @Test func aKeyWithoutASeparatorColorsTheWholeNonWhitespaceRemainder() {
        let oldPalette = EditorStyle.palette
        defer { EditorStyle.apply(oldPalette, key: "ini-restore-\(UUID().uuidString)") }
        let key = ThemeColor.rgb(red: 0, green: 0, blue: 1, alpha: 1)
        EditorStyle.apply(palette(tokens: ["ini.key": key]), key: "ini-key-only-\(UUID().uuidString)")

        let result = parts(" \tkey with spaces")

        #expect(result.count == 1)
        #expect(result[0].1 == NSRange(location: 2, length: 15))
        #expect(result[0].0.isEqual(key.nsColor))
    }

    @Test(arguments: ["", "   ", "\t"])
    func blankOrWhitespaceOnlyLinesHaveNoTokens(line: String) {
        #expect(parts(line).isEmpty)
    }

    @Test func rangesStayRelativeToTheWholeDocumentAndUseUtf16Offsets() {
        let text = "ignored\n  🙂key=value\nlast" as NSString
        let line = text.range(of: "  🙂key=value")
        let result = IniHighlighter.parts(of: text, line: line)
        #expect(result.count == 2)
        #expect(result[0].1 == NSRange(location: line.location + 2, length: 5))
        #expect(result[1].1 == NSRange(location: line.location + 7, length: 1))
    }

    @Test(arguments: ["=value", ":value"])
    func emptyKeysStillReturnTheSeparator(line: String) {
        let result = parts(line)
        #expect(result.count == 2)
        #expect(result[0].1 == NSRange(location: 0, length: 0))
        #expect(result[1].1 == NSRange(location: 0, length: 1))
    }
}
