// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FilesToolbarEditor")
struct FilesToolbarEditorTests {
    @Test func spaceAndTheFlexibleSpaceAreSpaces() {
        #expect(FilesToolbarEditor.isSpace(ToolbarLayout.spaceToken))
        #expect(FilesToolbarEditor.isSpace(ToolbarLayout.flexToken))
        #expect(!FilesToolbarEditor.isSpace("trash"))
        // A placed space ("space-1") is the bar's, not the palette's.
        #expect(!FilesToolbarEditor.isSpace("space-1"))
    }

    @Test func spacesHaveTheirOwnTitles() {
        #expect(FilesToolbarEditor.title(ToolbarLayout.spaceToken) == L10n.t("native.files.toolbarSpace"))
        #expect(FilesToolbarEditor.title(ToolbarLayout.flexToken) == L10n.t("native.files.toolbarFlexibleSpace"))
        #expect(StringCatalog.entries["native.files.toolbarSpace"]?.japanese != nil)
        #expect(StringCatalog.entries["native.files.toolbarFlexibleSpace"]?.japanese != nil)
    }

    @Test func buttonsUseTheCatalogsTitle() {
        #expect(FilesToolbarEditor.title("trash") == FilesToolbarCatalog.title("trash"))
    }

    @Test func theEditorsTextsAreTranslated() {
        for key in [
            "native.files.toolbarEditor.dragItems", "native.files.toolbarEditor.dragDefaults",
            "native.files.toolbarEditor.restoreDefaults", "native.files.toolbarEditor.done",
            "native.files.toolbarEditor.groups", "native.files.toolbarEditor.removeSpace",
            "native.files.toolbarEditor.addSpace", "native.files.toolbarEditor.stack",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
