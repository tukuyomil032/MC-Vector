// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("EditorSettings")
@MainActor
struct EditorSettingsTests {
    /// Settings on a defaults domain of their own.
    private func settings() -> (EditorSettings, UserDefaults) {
        let name = "test.editor.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (EditorSettings(defaults: defaults), defaults)
    }

    @Test func freshSettingsUseTheDefaults() {
        let (settings, _) = settings()
        #expect(settings.themeID == EditorThemes.defaultID)
        #expect(settings.fontSize == EditorSettings.defaultFontSize)
        #expect(!settings.wrapLines)
        #expect(!settings.showInvisibles)
        #expect(settings.suggestWhileTyping)
        #expect(settings.inlineSuggestions)
    }

    @Test func everyChangeIsSavedAndReadBack() {
        let (settings, defaults) = settings()
        settings.themeID = "github"
        settings.fontSize = 17
        settings.wrapLines = true
        settings.showInvisibles = true
        settings.suggestWhileTyping = false
        settings.inlineSuggestions = false
        let reloaded = EditorSettings(defaults: defaults)
        #expect(reloaded.themeID == "github")
        #expect(reloaded.fontSize == 17)
        #expect(reloaded.wrapLines)
        #expect(reloaded.showInvisibles)
        #expect(!reloaded.suggestWhileTyping)
        #expect(!reloaded.inlineSuggestions)
    }

    @Test(arguments: [(1.0, 9.0), (9, 9), (28, 28), (40, 28), (-5, 9), (13.5, 13.5)])
    func fontSizesStayInRange(set: Double, expected: Double) {
        let (settings, defaults) = settings()
        settings.fontSize = set
        #expect(settings.fontSize == expected)
        #expect(defaults.double(forKey: "editor.fontSize") == expected)
    }

    @Test func zoomStepsAndResets() {
        let (settings, _) = settings()
        settings.zoom(by: 2)
        #expect(settings.fontSize == EditorSettings.defaultFontSize + 2)
        settings.zoom(by: 100)
        #expect(settings.fontSize == EditorSettings.fontSizes.upperBound)
        settings.zoom(by: -100)
        #expect(settings.fontSize == EditorSettings.fontSizes.lowerBound)
        settings.resetZoom()
        #expect(settings.fontSize == EditorSettings.defaultFontSize)
    }

    @Test func theFontIsMonospacedAtTheSize() {
        let (settings, _) = settings()
        settings.fontSize = 20
        #expect(settings.font.pointSize == 20)
        #expect(settings.font.isFixedPitch)
    }
}
