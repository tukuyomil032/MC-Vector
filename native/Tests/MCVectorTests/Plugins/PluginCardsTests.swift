// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import SwiftUI
import Testing

@testable import MCVector

@Suite("PluginCards")
struct PluginCardsTests {
    @Test func compatibilityBadgesHaveTheirWordAndColor() {
        #expect(CompatibilityBadge.style(.compatible) == ("plugins.browser.compatCompatible", .green))
        #expect(CompatibilityBadge.style(.incompatible) == ("plugins.browser.compatIncompatible", .red))
        #expect(CompatibilityBadge.style(.unknown) == ("plugins.browser.compatUnknown", .secondary))
    }

    @Test func badgeWordsAreTranslated() {
        for compatibility in [PluginCompatibility.compatible, .incompatible, .unknown] {
            let key = CompatibilityBadge.style(compatibility).key
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }

    @Test(arguments: [(UInt64(0), "0"), (999, "999"), (1_000, "1K"), (12_345, "12.3K"), (1_500_000, "1.5M")])
    func downloadsAreShortInEnglish(downloads: UInt64, text: String) {
        #expect(DownloadCount.text(downloads, language: "en") == text)
    }

    @Test func downloadsUseTheLanguagesUnits() {
        #expect(DownloadCount.text(12_345, language: "ja") != DownloadCount.text(12_345, language: "en"))
    }

    @Test func anInstalledJarShowsItsVersion() {
        #expect(InstalledRow.subtitle(fileName: "EssentialsX.jar", version: "2.21.0") == "EssentialsX.jar · 2.21.0")
    }

    @Test func aJarTheAppDidNotInstallSaysLocal() {
        #expect(
            InstalledRow.subtitle(fileName: "Custom.jar", version: nil)
                == "Custom.jar · \(L10n.t("plugins.browser.localSource"))")
    }
}

/// Labels compared as a pair.
private func == (lhs: (key: String, color: Color), rhs: (String, Color)) -> Bool {
    lhs.key == rhs.0 && lhs.color == rhs.1
}
