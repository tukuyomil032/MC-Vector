// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Names and symbols of the Files toolbar's buttons, by the ids ToolbarLayout
/// stores.
enum FilesToolbarCatalog {
    private struct Entry {
        let symbol: String
        let titleKey: String

        init(_ symbol: String, _ titleKey: String) {
            self.symbol = symbol
            self.titleKey = titleKey
        }
    }

    /// The Move symbol, also used by the context menus. arrow.forward.folder is new in
    /// macOS 26 (SF Symbols 7); before that the button would have no icon.
    static let moveSymbol: String = {
        if #available(macOS 26, *) { return "arrow.forward.folder" }
        return "folder"
    }()

    private static let table: [String: Entry] = [
        "back": Entry("chevron.left", "native.files.back"),
        "forward": Entry("chevron.right", "native.files.forward"),
        "icons": Entry(FilesViewMode.icons.symbol, FilesViewMode.icons.titleKey),
        "list": Entry(FilesViewMode.list.symbol, FilesViewMode.list.titleKey),
        "columns": Entry(FilesViewMode.columns.symbol, FilesViewMode.columns.titleKey),
        "gallery": Entry(FilesViewMode.gallery.symbol, FilesViewMode.gallery.titleKey),
        "group": Entry("square.grid.3x1.below.line.grid.1x2", "native.files.groupBy"),
        "new": Entry("plus", "native.files.new"),
        "rename": Entry("pencil", "files.contextMenu.rename"),
        "duplicate": Entry("plus.square.on.square", "native.files.duplicate"),
        "move": Entry(moveSymbol, "files.toolbar.move"),
        "compress": Entry("doc.zipper", "files.toolbar.compress"),
        "extract": Entry("arrow.up.bin", "files.toolbar.extract"),
        "trash": Entry("trash", "native.files.moveToTrash"),
        "finder": Entry("macwindow", "native.files.openInFinder"),
        "search": Entry("magnifyingglass", "native.files.filter"),
        "selectAll": Entry("checkmark.square", "native.files.selectAll"),
        "favorites": Entry("star", "native.files.favorites"),
        "quicklook": Entry("eye", "native.files.quickLook"),
        "info": Entry("info.circle", "native.files.getInfo"),
        "copyPath": Entry("link", "native.files.copyPath"),
        "copy": Entry("doc.on.doc", "native.files.toolbarCopy"),
        "paste": Entry("doc.on.clipboard", "native.files.toolbarPaste"),
        "newFolderWithSelection": Entry("folder.badge.plus", "native.files.toolbarNewFolderWithSelection"),
        "share": Entry("square.and.arrow.up", "native.files.toolbarShare"),
        "undo": Entry("arrow.uturn.backward", "native.files.toolbarUndo"),
        "validate": Entry("checkmark.seal", "native.files.toolbarValidate"),
        "hidden": Entry("eye.slash", "native.files.showHidden"),
        "reload": Entry("arrow.clockwise", "native.files.refresh"),
    ]

    static func title(_ id: String) -> String {
        table[id].map { L10n.t($0.titleKey) } ?? id
    }

    static func symbol(_ id: String) -> String {
        table[id]?.symbol ?? "questionmark"
    }

    /// The real Finder icon for Open in Finder; the symbol for the rest.
    @ViewBuilder
    static func icon(_ id: String) -> some View {
        if id == "finder" {
            Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"))
                .resizable()
                .frame(width: 17, height: 17)
        } else {
            Image(systemName: symbol(id))
        }
    }
}
