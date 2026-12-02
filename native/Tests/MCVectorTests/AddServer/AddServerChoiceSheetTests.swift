// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// AddServerChoiceSheet: when Next is enabled and which sheet each choice opens.
/// Pure values, no core.
@Suite("AddServerChoiceSheet")
@MainActor
struct AddServerChoiceSheetTests {
    @Test func nextNeedsAChoice() {
        #expect(!AddServerChoiceRules.canContinue(nil))
        #expect(AddServerChoiceRules.canContinue(.create))
        #expect(AddServerChoiceRules.canContinue(.importFolder))
    }

    @Test func creatingOpensTheCreateForm() {
        #expect(AddServerChoiceRules.nextSheet(for: .create) == .addServer)
    }

    @Test func importingOpensTheImportForm() {
        #expect(AddServerChoiceRules.nextSheet(for: .importFolder) == .importServer)
    }

    @Test func nothingChosenOpensNothing() {
        #expect(AddServerChoiceRules.nextSheet(for: nil) == nil)
    }

    @Test func bothWaysAreListedCreateFirst() {
        #expect(AddServerChoiceSheet.Choice.allCases == [.create, .importFolder])
    }

    @Test func eachWayHasItsOwnTextAndARealSymbol() {
        for choice in AddServerChoiceSheet.Choice.allCases {
            #expect(StringCatalog.entries[choice.titleKey]?.japanese != nil, "\(choice.titleKey)")
            #expect(StringCatalog.entries[choice.hintKey]?.japanese != nil, "\(choice.hintKey)")
            #expect(NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil) != nil, "\(choice.symbol)")
        }
        #expect(AddServerChoiceSheet.Choice.create.titleKey != AddServerChoiceSheet.Choice.importFolder.titleKey)
    }

    @Test func theSheetIsCompact() {
        #expect(AddServerChoiceSheet.width <= 420)
    }

    @Test func everyKeyTheSheetUsesHasJapaneseText() {
        let keys = [
            "addServer.choice.title", "addServer.choice.newServer", "addServer.choice.newServerHint",
            "addServer.choice.importServer", "addServer.choice.importServerHint", "common.cancel", "common.next",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
