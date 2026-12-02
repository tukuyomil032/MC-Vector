// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FilesView")
struct FilesViewTests {
    @Test func hidingDotfilesDeselectsThem() {
        #expect(FilesView.visibleSelection([".env", "a.yml", ".git"], showsHidden: false) == ["a.yml"])
        #expect(FilesView.visibleSelection([".env"], showsHidden: false).isEmpty)
    }

    @Test func showingThemKeepsTheSelection() {
        #expect(FilesView.visibleSelection([".env", "a.yml"], showsHidden: true) == [".env", "a.yml"])
    }

    @Test func aDotInsideANameIsNotHidden() {
        #expect(
            FilesView.visibleSelection(["server.properties", "a.b.c"], showsHidden: false) == [
                "server.properties", "a.b.c",
            ])
    }

    @Test func theMenuTitleIsTranslated() {
        #expect(StringCatalog.entries["native.files.menu.customizeToolbar"]?.japanese != nil)
    }
}
