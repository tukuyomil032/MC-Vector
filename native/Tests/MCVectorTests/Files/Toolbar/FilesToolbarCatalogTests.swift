// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("FilesToolbarCatalog")
struct FilesToolbarCatalogTests {
    /// Every button either toolbar can hold, and search.
    static let buttons = Array(Set(ToolbarLayout.allItems + ToolbarLayout.finderItems).subtracting(["flex"])).sorted()

    @Test(arguments: buttons)
    func everyButtonHasARealSymbol(id: String) {
        let symbol = FilesToolbarCatalog.symbol(id)
        #expect(symbol != "questionmark", "\(id) is not in the catalog")
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(id): \(symbol)")
    }

    /// arrow.forward.folder only exists from macOS 26; macOS 15 gets a folder instead of no icon.
    @Test func moveUsesASymbolThisMacHas() {
        let symbol = FilesToolbarCatalog.moveSymbol
        #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        #expect(FilesToolbarCatalog.symbol("move") == symbol)
        if #available(macOS 26, *) {
            #expect(symbol == "arrow.forward.folder")
        } else {
            #expect(symbol == "folder")
        }
    }

    @Test(arguments: buttons)
    func everyButtonHasATranslatedTitle(id: String) {
        let title = FilesToolbarCatalog.title(id)
        #expect(title != id, "\(id) has no title key")
        #expect(StringCatalog.entries[title] != nil, "\(id): \(title) is not translated")
    }

    @Test func unknownIDsFallBackToThemselvesAndAQuestionMark() {
        #expect(FilesToolbarCatalog.title("nope") == "nope")
        #expect(FilesToolbarCatalog.symbol("nope") == "questionmark")
    }

    @Test func viewModeButtonsShareTheViewModesSymbols() {
        for mode in FilesViewMode.allCases {
            #expect(FilesToolbarCatalog.symbol(mode.rawValue) == mode.symbol)
        }
    }

    @Test func copyAndCopyPathLookDifferent() {
        #expect(FilesToolbarCatalog.symbol("copy") != FilesToolbarCatalog.symbol("copyPath"))
        #expect(FilesToolbarCatalog.symbol("copy") != FilesToolbarCatalog.symbol("paste"))
    }

    @Test func symbolsAreDistinctExceptForTheViewMenu() {
        let symbols = Self.buttons.map(FilesToolbarCatalog.symbol)
        #expect(Set(symbols).count == symbols.count)
    }
}
