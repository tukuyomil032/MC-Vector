// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import Testing

@testable import MCVector

@Suite("BackupsLayout", .serialized)
@MainActor
struct BackupsLayoutTests {
    @Test func theLayoutsAreCardsThenTable() {
        #expect(BackupsLayout.allCases == [.cards, .table])
    }

    @Test func theRawValuesAreTheStoredNames() {
        #expect(BackupsLayout.cards.rawValue == "cards")
        #expect(BackupsLayout.table.rawValue == "table")
        #expect(BackupsLayout.allCases.map(\.id) == ["cards", "table"])
    }

    @Test func anUnknownOrDifferentlyCasedStoredNameIsNoLayout() {
        #expect(BackupsLayout(rawValue: "list") == nil)
        #expect(BackupsLayout(rawValue: "") == nil)
        #expect(BackupsLayout(rawValue: "Table") == nil)
    }

    @Test func theStorageKeyIsFixed() {
        #expect(BackupsLayout.storageKey == "backups.layout")
    }

    @Test func eachLayoutHasItsTitleKeyAndSymbol() {
        #expect(BackupsLayout.cards.titleKey == "native.settings.backupsLayout.cards")
        #expect(BackupsLayout.table.titleKey == "native.settings.backupsLayout.table")
        #expect(BackupsLayout.cards.symbol == "rectangle.grid.1x2")
        #expect(BackupsLayout.table.symbol == "tablecells")
    }

    @Test func everySymbolIsARealSystemImage() {
        for layout in BackupsLayout.allCases {
            #expect(NSImage(systemSymbolName: layout.symbol, accessibilityDescription: nil) != nil, "\(layout.symbol)")
        }
    }

    @Test func everyTitleIsTranslated() {
        for layout in BackupsLayout.allCases {
            #expect(StringCatalog.entries[layout.titleKey]?.japanese != nil, "\(layout.titleKey)")
        }
    }

    @Test func theChosenLayoutIsReadBackFromDefaults() {
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: BackupsLayout.storageKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: BackupsLayout.storageKey)
            } else {
                defaults.removeObject(forKey: BackupsLayout.storageKey)
            }
        }

        defaults.set(BackupsLayout.table.rawValue, forKey: BackupsLayout.storageKey)
        let stored = defaults.string(forKey: BackupsLayout.storageKey).flatMap(BackupsLayout.init(rawValue:))
        #expect(stored == .table)

        defaults.set("gallery", forKey: BackupsLayout.storageKey)
        let unknown = defaults.string(forKey: BackupsLayout.storageKey).flatMap(BackupsLayout.init(rawValue:))
        #expect(unknown == nil)
    }
}
