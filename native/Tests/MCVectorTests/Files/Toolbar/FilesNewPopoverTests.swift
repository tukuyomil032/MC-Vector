// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("FilesNewPopover")
struct FilesNewPopoverTests {
    @Test func theRowsAreNewFolderNewFileAndImport() {
        #expect(FilesNewPopover.Item.allCases == [.folder, .file, .importFiles])
    }

    @Test(arguments: FilesNewPopover.Item.allCases)
    func eachRowIsTranslatedAndHasItsSymbol(item: FilesNewPopover.Item) {
        #expect(StringCatalog.entries[item.titleKey]?.japanese != nil, "\(item.titleKey)")
        #expect(NSImage(systemSymbolName: item.symbol, accessibilityDescription: nil) != nil, "\(item.symbol)")
    }

    @Test func eachRowLooksDifferent() {
        let items = FilesNewPopover.Item.allCases
        #expect(Set(items.map(\.titleKey)).count == items.count)
        #expect(Set(items.map(\.symbol)).count == items.count)
    }
}
