// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI
import Testing

@testable import MCVector

@Suite("EditorSettingsPane")
@MainActor
struct EditorSettingsPaneTests {
    // MARK: Font size

    @Test func theFontSizeIsShownInWholePoints() {
        #expect(EditorSettingsPane.fontSizeLabel(13) == "13 pt")
    }

    @Test func theSliderEndsAndTheDefaultAreShownToo() {
        #expect(EditorSettingsPane.fontSizeLabel(EditorSettings.fontSizes.lowerBound) == "9 pt")
        #expect(EditorSettingsPane.fontSizeLabel(EditorSettings.fontSizes.upperBound) == "28 pt")
        #expect(EditorSettingsPane.fontSizeLabel(EditorSettings.defaultFontSize) == "13 pt")
    }

    // MARK: Theme cards

    @Test func aThemeCardIsAButtonAndThePickedOneIsAlsoSelected() {
        #expect(ThemeGrid.traits(isSelected: true) == [.isButton, .isSelected])
        #expect(ThemeGrid.traits(isSelected: false) == .isButton)
    }

    @Test func thePickedCardHasTheThickerRing() {
        #expect(ThemeCard.ringWidth(isSelected: true) == 2.5)
        #expect(ThemeCard.ringWidth(isSelected: false) == 1)
    }

    @Test func onlyAnUnpickedCardLiftsOnHover() {
        #expect(ThemeCard.hoverScale(isHovered: true, isSelected: false) == 1.02)
        #expect(ThemeCard.hoverScale(isHovered: true, isSelected: true) == 1)
        #expect(ThemeCard.hoverScale(isHovered: false, isSelected: false) == 1)
    }

    @Test func thePickedThemeNameIsBold() {
        #expect(ThemeCard.nameWeight(isSelected: true) == .semibold)
        #expect(ThemeCard.nameWeight(isSelected: false) == .regular)
    }

    // MARK: Sample colors

    @Test func aTokenTheThemeColorsIsDrawnInItsColor() {
        let palette = Self.palette(tokens: ["string": .system("systemRed")])
        #expect(ThemeSample.tokenColor(palette, token: "string") == NSColor.systemRed)
    }

    @Test func aTokenTheThemeLeavesOutIsDrawnInTheTextColor() {
        let palette = Self.palette(tokens: [:])
        #expect(ThemeSample.tokenColor(palette, token: "string") == NSColor.systemGreen)
    }

    private static func palette(tokens: [String: ThemeColor]) -> EditorTheme.Palette {
        let gray = ThemeColor.rgb(red: 0.5, green: 0.5, blue: 0.5, alpha: 1)
        return EditorTheme.Palette(
            background: gray, foreground: .system("systemGreen"), selection: gray, currentLine: gray,
            lineNumber: gray, cursor: gray, faint: gray, tokens: tokens)
    }

    // MARK: Keys

    @Test(arguments: [
        "native.settings.editor.theme",
        "native.settings.editor.text",
        "native.settings.editor.fontSize",
        "native.settings.editor.wrapLines",
        "native.settings.editor.showInvisibles",
        "native.settings.editor.suggestions",
        "native.settings.editor.suggestWhileTyping",
        "native.settings.editor.inlineSuggestions",
        "native.settings.editor.automatic",
    ])
    func everyTextThePaneShowsIsTranslated(key: String) {
        #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
    }

    @Test func theThemeHelpIsTranslated() {
        #expect(StringCatalog.entries["native.help.native.settings.editor.theme"]?.japanese != nil)
    }
}
