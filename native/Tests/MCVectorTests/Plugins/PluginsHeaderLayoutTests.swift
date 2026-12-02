// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("PluginsHeaderLayout")
struct PluginsHeaderLayoutTests {
    @Test func theTwoRowsStayTheDefault() {
        #expect(PluginsHeaderLayout.fallback == .rows)
        #expect(PluginsHeaderLayout.allCases == [.rows, .field])
    }

    @Test func theSettingHasItsOwnKey() {
        #expect(PluginsHeaderLayout.storageKey == "plugins.headerLayout")
        #expect(PluginsHeaderLayout.storageKey != PluginsPaging.storageKey)
    }

    @Test func aStoredValueReadsBack() {
        for layout in PluginsHeaderLayout.allCases {
            #expect(PluginsHeaderLayout(rawValue: layout.rawValue) == layout)
        }
        #expect(PluginsHeaderLayout(rawValue: "unknown") == nil)
    }

    @Test func everyChoiceIsTranslated() {
        for layout in PluginsHeaderLayout.allCases {
            #expect(StringCatalog.entries[layout.titleKey]?.japanese != nil, "\(layout.titleKey)")
        }
        #expect(StringCatalog.entries["native.settings.pluginsHeader"]?.japanese != nil)
        #expect(StringCatalog.entries["native.help.native.settings.pluginsHeader"]?.japanese != nil)
    }

    @Test func filtersCountOnlyWhatDiffersFromTheDefault() {
        #expect(PluginsHeaderLayout.activeFilterCount(category: nil, sort: .relevance) == 0)
        #expect(PluginsHeaderLayout.activeFilterCount(category: "economy", sort: .relevance) == 1)
        #expect(PluginsHeaderLayout.activeFilterCount(category: nil, sort: .downloads) == 1)
        #expect(PluginsHeaderLayout.activeFilterCount(category: "economy", sort: .downloads) == 2)
    }
}
