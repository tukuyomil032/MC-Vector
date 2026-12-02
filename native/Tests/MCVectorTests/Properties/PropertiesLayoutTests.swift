// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("PropertiesLayout")
@MainActor
struct PropertiesLayoutTests {
    private func decode(_ json: String) throws -> PropertiesLayout {
        try JSONDecoder().decode(PropertiesLayout.self, from: Data(json.utf8))
    }

    /// The layout the app ships (native/Resources/PropertiesLayout.json), read from the repo.
    private func shippedLayout() throws -> PropertiesLayout {
        let url = TestDirectory.nativeDirectory.appendingPathComponent("Resources/PropertiesLayout.json")
        return try JSONDecoder().decode(PropertiesLayout.self, from: Data(contentsOf: url))
    }

    @Test func theShippedLayoutDecodesWithUniqueKeysAndSaneRanges() throws {
        let layout = try shippedLayout()
        #expect(layout.categories.count == 9)
        let keys = layout.categories.flatMap(\.keys)
        #expect(keys.count == 62)
        #expect(Set(keys.map(\.key)).count == keys.count)
        for key in keys {
            if let min = key.min, let max = key.max {
                #expect(min <= max, "\(key.key)")
            }
            if key.control == .choice {
                #expect(!(key.choices ?? []).isEmpty, "\(key.key)")
            }
        }
    }

    @Test func noKeyIsBothHiddenAndInACard() throws {
        let layout = try shippedLayout()
        let shown = Set(layout.categories.flatMap(\.keys).map(\.key))
        #expect(Set(layout.hidden).isDisjoint(with: shown))
        #expect(layout.hidden.count == 7)
    }

    @Test func theTestRunnerHasNoAppLayoutSoTheBundledOneIsEmpty() {
        // The app bundle holds PropertiesLayout.json; the test runner's bundle does not.
        #expect(PropertiesLayout.bundled.categories.isEmpty)
        #expect(PropertiesLayout.bundled.hidden.isEmpty)
    }

    @Test func theControlsDecodeFromTheirNamesAndAnUnknownOneFails() throws {
        for name in ["text", "secret", "toggle", "number", "choice"] {
            let layout = try decode(
                """
                {"hidden": [], "categories": [{"id": "c", "title": {"en": "C", "ja": "C"}, "symbol": "s",
                 "column": 0, "keys": [{"key": "k", "control": "\(name)", "label": {"en": "K", "ja": "K"}}]}]}
                """)
            #expect(layout.categories[0].keys[0].control.rawValue == name)
        }
        #expect(throws: (any Error).self) {
            try decode(
                """
                {"hidden": [], "categories": [{"id": "c", "title": {"en": "C", "ja": "C"}, "symbol": "s",
                 "column": 0, "keys": [{"key": "k", "control": "slider", "label": {"en": "K", "ja": "K"}}]}]}
                """)
        }
    }

    @Test func aLabelShowsTheLanguageTheAppIsIn() {
        let text = PropertiesLayout.Text(en: "Motd", ja: "メッセージ")
        #expect(text.current == (L10n.language == "ja" ? "メッセージ" : "Motd"))
    }

    @Test func noSchemaDocumentationIsLoadedWithoutTheAppBundle() {
        #expect(PropertiesLayout.docs(software: "Paper", version: "1.21.10").isEmpty)
        #expect(PropertiesLayout.docs(software: nil, version: nil).isEmpty)
    }
}
