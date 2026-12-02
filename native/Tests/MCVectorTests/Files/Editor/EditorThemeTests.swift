// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("EditorTheme")
struct EditorThemeTests {
    /// The bundled theme files, read from native/Resources (the test bundle has none).
    static let themeFiles: [URL] = {
        let folder = TestDirectory.nativeDirectory.appendingPathComponent("Resources/EditorThemes")
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }()

    private func decodeColor(_ text: String) throws -> ThemeColor {
        try JSONDecoder().decode(ThemeColor.self, from: Data("\"\(text)\"".utf8))
    }

    private func palette(tokens: [String: ThemeColor]) -> EditorTheme.Palette {
        let gray = ThemeColor.rgb(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        return EditorTheme.Palette(
            background: gray, foreground: gray, selection: gray, currentLine: gray, lineNumber: gray, cursor: gray,
            faint: gray, tokens: tokens)
    }

    // MARK: Bundled themes

    @Test func theDefaultAndSevenOthersAreBundled() {
        #expect(Self.themeFiles.count == 8)
        #expect(Self.themeFiles.contains { $0.lastPathComponent == "\(EditorThemes.defaultIDValue).json" })
    }

    @Test(arguments: themeFiles)
    func everyThemeDecodesWithBothAppearances(url: URL) throws {
        let theme = try JSONDecoder().decode(EditorTheme.self, from: Data(contentsOf: url))
        #expect(theme.id == url.deletingPathExtension().lastPathComponent)
        #expect(!theme.name.isEmpty)
        #expect(theme.light != nil || theme.dark != nil)
    }

    @Test(arguments: themeFiles)
    func everyThemeColorsTheCommonCaptures(url: URL) throws {
        let theme = try JSONDecoder().decode(EditorTheme.self, from: Data(contentsOf: url))
        for isDark in [false, true] {
            let palette = theme.palette(dark: isDark)
            for capture in ["comment", "string", "number", "property", "keyword"] {
                #expect(palette.color(forToken: capture) != nil, "\(theme.id) dark=\(isDark): \(capture)")
            }
        }
    }

    @Test(arguments: themeFiles)
    func everySystemColorAThemeNamesExists(url: URL) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #""system:([A-Za-z]+)""#)
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range(at: 1), in: text) else { continue }
            let name = String(text[range])
            #expect(
                NSColor.responds(to: NSSelectorFromString(name))
                    || NSColor.responds(to: NSSelectorFromString(name + "Color")),
                "\(url.lastPathComponent): \(name)")
        }
    }

    @Test func themeIDsAreUnique() throws {
        let ids = try Self.themeFiles.map { try JSONDecoder().decode(EditorTheme.self, from: Data(contentsOf: $0)).id }
        #expect(Set(ids).count == ids.count)
    }

    // MARK: Palettes

    @Test func aThemeWithOneVariantUsesItInBothAppearances() {
        let light = palette(tokens: ["comment": .system("systemGreen")])
        let theme = EditorTheme(id: "one", name: "One", light: light, dark: nil)
        #expect(theme.palette(dark: true).color(forToken: "comment") == NSColor.systemGreen)
        #expect(!theme.isAutomatic)
    }

    @Test func aThemeWithNeitherVariantFallsBackToSystemColors() {
        let theme = EditorTheme(id: "none", name: "None", light: nil, dark: nil)
        #expect(theme.palette(dark: false).tokens.isEmpty)
        #expect(theme.palette(dark: true).foreground.nsColor == NSColor.textColor)
    }

    @Test func bothVariantsMakeItAutomatic() {
        let theme = EditorTheme(id: "both", name: "Both", light: palette(tokens: [:]), dark: palette(tokens: [:]))
        #expect(theme.isAutomatic)
    }

    @Test func themesAreEqualByID() {
        let first = EditorTheme(id: "x", name: "A", light: nil, dark: nil)
        let second = EditorTheme(id: "x", name: "B", light: palette(tokens: [:]), dark: nil)
        #expect(first == second)
        #expect(Set([first, second]).count == 1)
    }

    @Test func theLongestCapturePrefixWins() {
        let palette = palette(tokens: [
            "string": .system("systemRed"), "string.special": .system("systemBlue"),
        ])
        #expect(palette.color(forToken: "string.special.key") == NSColor.systemBlue)
        #expect(palette.color(forToken: "string.escape") == NSColor.systemRed)
        #expect(palette.color(forToken: "STRING") == NSColor.systemRed)
        #expect(palette.color(forToken: "number") == nil)
    }

    @Test func fieldCapturesUseThePropertyColor() {
        let palette = palette(tokens: ["property": .system("systemOrange")])
        #expect(palette.color(forToken: "field") == NSColor.systemOrange)
        #expect(palette.color(forToken: "field.name") == NSColor.systemOrange)
    }

    // MARK: Colors

    @Test func sixDigitHexIsOpaque() throws {
        guard case .rgb(let red, let green, let blue, let alpha) = try decodeColor("#FF8000") else {
            Issue.record("expected rgb")
            return
        }
        #expect(red == 1)
        #expect(abs(green - 128.0 / 255) < 1e-9)
        #expect(blue == 0)
        #expect(alpha == 1)
    }

    @Test func eightDigitHexCarriesAlpha() throws {
        guard case .rgb(_, _, _, let alpha) = try decodeColor("#00000080") else {
            Issue.record("expected rgb")
            return
        }
        #expect(abs(alpha - 128.0 / 255) < 1e-9)
    }

    @Test func systemColorsAreLookedUpByEitherSpelling() throws {
        #expect(try decodeColor("system:systemPink").nsColor == NSColor.systemPink)
        #expect(try decodeColor("system:systemPinkColor").nsColor == NSColor.systemPink)
        #expect(try decodeColor("system:textColor").nsColor == NSColor.textColor)
    }

    @Test func anUnknownSystemColorFallsBackInsteadOfCrashing() throws {
        // KVC on a missing name raised an Objective-C exception before.
        #expect(try decodeColor("system:noSuchColor").nsColor == NSColor.textColor)
        #expect(try decodeColor("system:").nsColor == NSColor.textColor)
    }

    @Test(arguments: ["FF0000", "#FFF", "#GGGGGG", "#1234567", "", "system"])
    func badColorsFailToDecode(text: String) {
        #expect(throws: DecodingError.self) { try decodeColor(text) }
    }
}

extension EditorThemes {
    /// The default id without touching the main-actor catalog.
    nonisolated static let defaultIDValue = "xcode"
}
