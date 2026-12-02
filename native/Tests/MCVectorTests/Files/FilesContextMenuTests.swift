// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// Which right-click items appear for the chosen entries.
@Suite("FilesContextMenu")
struct FilesContextMenuTests {
    let items = [Fixtures.row("plugins", directory: true), Fixtures.row("a.yml"), Fixtures.row("w.zip")]

    @Test func singleIsOnlyForOneEntry() {
        #expect(FilesContextMenu.single(["a.yml"]) == "a.yml")
        #expect(FilesContextMenu.single(["a.yml", "w.zip"]) == nil)
        #expect(FilesContextMenu.single([]) == nil)
    }

    @Test func openWithIsForFilesAndFavoritesForFolders() {
        #expect(FilesContextMenu.isFile("a.yml", in: items))
        #expect(!FilesContextMenu.isFile("plugins", in: items))
        #expect(FilesContextMenu.isFolder("plugins", in: items))
        #expect(!FilesContextMenu.isFolder("a.yml", in: items))
    }

    @Test func anEntryNotInTheListingIsNeither() {
        #expect(!FilesContextMenu.isFile("gone.txt", in: items))
        #expect(!FilesContextMenu.isFolder("gone", in: items))
    }

    @Test func extractNeedsEveryEntryToBeAZip() {
        #expect(FilesContextMenu.canExtract(["w.zip"]))
        #expect(FilesContextMenu.canExtract(["w.zip", "b.ZIP"]))
        #expect(!FilesContextMenu.canExtract(["w.zip", "a.yml"]))
        #expect(!FilesContextMenu.canExtract([]))
    }

    @Test func revealShowsTheFirstByName() {
        #expect(FilesContextMenu.revealTarget(["a.yml"]) == "a.yml")
        #expect(FilesContextMenu.revealTarget(["w.zip", "b.yml", "plugins"]) == "b.yml")
    }

    @Test func theMenuTextsAreTranslated() {
        for key in [
            "native.files.open", "native.files.openWith", "native.files.openWithOther", "native.files.openWithDefault",
            "native.files.quickLook", "native.files.getInfo", "files.contextMenu.rename", "native.files.duplicate",
            "files.contextMenu.moveItem", "files.contextMenu.compressItem", "files.contextMenu.extractItem",
            "native.files.toolbarValidate", "native.files.toolbarCopy", "native.files.toolbarShare",
            "native.files.revealInFinder", "native.files.copyPath", "native.files.addFavorite",
            "native.files.removeFavorite", "native.files.moveToTrash", "native.files.newFolder", "native.files.newFile",
            "native.files.importFiles", "native.files.paste", "files.contextMenu.move", "native.files.openInFinder",
            "native.files.refresh",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
