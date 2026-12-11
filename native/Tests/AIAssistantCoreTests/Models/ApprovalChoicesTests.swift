// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Test shared approval-choice coding and canonical tool-call matching. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

struct ApprovalChoicesTests {
    @Test func choicesRoundTripWithCodable() throws {
        let choices = ApprovalChoices(backupFirst: true, pluginVersionID: "version-2")
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(ApprovalChoices.self, from: data) == choices)
    }

    @Test func storeMatchesCanonicalArgumentsAndConsumesOnce() async {
        let store = ApprovalChoiceStore()
        let first: JSONValue = .object([
            "project": .string("essentialsx"),
            "options": .object(["loader": .string("paper"), "gameVersion": .string("1.21.4")]),
        ])
        let reordered: JSONValue = .object([
            "options": .object(["gameVersion": .string("1.21.4"), "loader": .string("paper")]),
            "project": .string("essentialsx"),
        ])
        let choices = ApprovalChoices(backupFirst: false, pluginVersionID: "v2")

        await store.record(toolName: "install_plugin", arguments: first, choices: choices)

        #expect(await store.take(toolName: "install_plugin", arguments: reordered) == choices)
        #expect(await store.take(toolName: "install_plugin", arguments: first) == nil)
        #expect(await store.take(toolName: "remove_plugin", arguments: first) == nil)
    }

    @Test func emptyChoicesAreNotStored() async {
        let store = ApprovalChoiceStore()
        let arguments: JSONValue = .object(["file": .string("plugins/example.jar")])

        await store.record(toolName: "remove_plugin", arguments: arguments, choices: ApprovalChoices())

        #expect(await store.take(toolName: "remove_plugin", arguments: arguments) == nil)
    }
}
