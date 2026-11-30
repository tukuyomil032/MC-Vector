// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("PluginsPaging")
struct PluginsPagingTests {
    @Test func theChoicesAreInfiniteThenPages() {
        #expect(PluginsPaging.allCases == [.infinite, .pages])
    }

    @Test func theRawValuesAreWhatIsStored() {
        #expect(PluginsPaging.infinite.rawValue == "infinite")
        #expect(PluginsPaging.pages.rawValue == "pages")
        #expect(PluginsPaging(rawValue: "pages") == .pages)
        #expect(PluginsPaging(rawValue: "endless") == nil)
        #expect(PluginsPaging.allCases.map(\.id) == ["infinite", "pages"])
    }

    @Test func thePreferenceIsStoredUnderOneAppWideKey() {
        #expect(PluginsPaging.storageKey == "plugins.paging")
    }

    @Test func eachChoiceHasItsTitleAndSymbol() {
        #expect(PluginsPaging.infinite.titleKey == "native.settings.pluginsPaging.infinite")
        #expect(PluginsPaging.pages.titleKey == "native.settings.pluginsPaging.pages")
        #expect(PluginsPaging.infinite.symbol == "arrow.down.to.line")
        #expect(PluginsPaging.pages.symbol == "book.pages")
    }

    @Test func eachTitleIsTranslated() {
        for choice in PluginsPaging.allCases {
            #expect(StringCatalog.entries[choice.titleKey] != nil, "\(choice.titleKey)")
        }
    }
}
