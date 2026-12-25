// SPDX-License-Identifier: MIT

import Testing

@testable import FilesKit

@Suite struct FilesPreferencesTests {
    /// Saved settings are found by these names, so changing one loses them.
    @Test func theKeysKeepTheirNames() {
        let keys = FilesPreferences()
        #expect(keys.prefix == "files.")
        #expect(keys.showsHiddenKey == "files.showHidden")
        #expect(keys.iconSizeKey == "files.iconSize")
        #expect(keys.defaultViewKey == "files.view.default")
        #expect(keys.groupingKey == "files.groupBy")
        #expect(keys.fileIconStyleKey == "files.icons.files")
        #expect(keys.folderIconStyleKey == "files.icons.folders")
        #expect(keys.toolbarLayoutKey == "files.toolbar.layout")
        #expect(keys.favoritesKey(rootID: "one") == "files.favorites:one")
        #expect(keys.viewKey(rootID: "one", folder: "a/b") == "files.view:one:a/b")
    }

    @Test func anotherPrefixSharesNoKey() {
        let keys = FilesPreferences(prefix: "other.")
        #expect(keys.iconSizeKey == "other.iconSize")
        #expect(keys.favoritesKey(rootID: "one") == "other.favorites:one")
    }
}
