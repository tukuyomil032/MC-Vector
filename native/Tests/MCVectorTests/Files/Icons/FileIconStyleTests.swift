// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FileIconStyle")
struct FileIconStyleTests {
    @Test func stylesHaveStableIdentityAndSettingsKeys() {
        #expect(FileIconStyle.allCases.map(\.rawValue) == ["color", "simple"])
        #expect(FileIconStyle.allCases.map(\.id) == [.color, .simple])
        #expect(FileIconStyle.filesKey == "files.icons.files")
        #expect(FileIconStyle.foldersKey == "files.icons.folders")
    }

    @Test func eachStyleHasItsLocalizedTitleKey() {
        #expect(FileIconStyle.color.titleKey == "native.settings.fileIcons.color")
        #expect(FileIconStyle.simple.titleKey == "native.settings.fileIcons.simple")
    }
}
