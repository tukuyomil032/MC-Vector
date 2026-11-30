// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// AddServerChoiceSheet: when Next is enabled and which sheet each choice opens.
/// Pure values, no core.
@Suite("AddServerChoiceSheet")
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
