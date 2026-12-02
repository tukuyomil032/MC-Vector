// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// The one-field header's texts; what it decides (the filter count) is
/// covered in PluginsHeaderLayoutTests.
@Suite("PluginsSearchBar")
struct PluginsSearchBarTests {
    @Test func everyTextItShowsIsTranslated() {
        for key in [
            "native.plugins.filter", "native.plugins.category", "native.plugins.allCategories",
            "plugins.browser.platformLabel", "plugins.browser.searchOn", "plugins.browser.sortLabel",
            "native.settings.clearSearch",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
