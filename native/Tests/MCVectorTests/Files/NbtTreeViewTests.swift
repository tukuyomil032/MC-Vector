// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore
import SwiftUI
import Testing

@testable import MCVector

/// How NBT tags look and what known values mean (NbtKind in NbtTreeView.swift).
@Suite("NbtTreeView")
struct NbtTreeViewTests {
    static let kinds = [
        "compound", "list", "string", "byte_array", "int_array", "long_array", "float", "double", "byte", "short",
        "int", "long",
    ]

    private func node(_ name: String, _ kind: String, _ value: String) -> NbtNode {
        NbtNode(id: 1, parent: nil, name: name, kind: kind, value: value, childCount: 0)
    }

    @Test(arguments: kinds)
    func everyKindHasARealSymbol(kind: String) {
        #expect(NSImage(systemSymbolName: NbtKind.symbol(kind), accessibilityDescription: nil) != nil)
    }

    @Test func containersAndScalarsLookDifferent() {
        #expect(NbtKind.symbol("compound") != NbtKind.symbol("int"))
        #expect(NbtKind.symbol("int_array") == NbtKind.symbol("long_array"))
        #expect(NbtKind.tint("compound") == .orange)
        #expect(NbtKind.tint("list") == .purple)
        #expect(NbtKind.tint("string") == .green)
        #expect(NbtKind.tint("byte_array") == .teal)
        #expect(NbtKind.tint("int") == .blue)
    }

    @Test(arguments: [(0, "survival"), (1, "creative"), (2, "adventure"), (3, "spectator")])
    func gameModesAreNamed(value: Int, mode: String) {
        #expect(NbtKind.gameMode(value) == L10n.t("native.world.gameMode.\(mode)"))
    }

    @Test func unknownGameModesHaveNoName() {
        #expect(NbtKind.gameMode(4) == nil)
        #expect(NbtKind.gameMode(-1) == nil)
    }

    @Test func lastPlayedReadsAsADate() {
        let text = NbtKind.meaning(of: node("LastPlayed", "long", "1700000000000"), locale: Locale(identifier: "en"))
        #expect(text?.contains("2023") == true)
        #expect(NbtKind.meaning(of: node("LastPlayed", "long", "0"), locale: .current) == nil)
        #expect(NbtKind.meaning(of: node("LastPlayed", "long", "x"), locale: .current) == nil)
    }

    @Test func gameTypeAndFlagsAreExplained() {
        #expect(NbtKind.meaning(of: node("GameType", "int", "1"), locale: .current) == NbtKind.gameMode(1))
        #expect(NbtKind.meaning(of: node("playerGameType", "int", "3"), locale: .current) == NbtKind.gameMode(3))
        #expect(NbtKind.meaning(of: node("hardcore", "byte", "0"), locale: .current) == L10n.t("native.nbt.no"))
        #expect(NbtKind.meaning(of: node("allowCommands", "byte", "1"), locale: .current) == L10n.t("native.nbt.yes"))
    }

    @Test func otherTagsHaveNoMeaning() {
        #expect(NbtKind.meaning(of: node("LastPlayed", "int", "5"), locale: .current) == nil)
        #expect(NbtKind.meaning(of: node("Score", "int", "5"), locale: .current) == nil)
    }
}
