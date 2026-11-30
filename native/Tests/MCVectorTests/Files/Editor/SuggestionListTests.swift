// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import MCVectorEditorKit
import SwiftUI
import Testing

@testable import MCVector

@Suite("SuggestionList")
@MainActor
struct SuggestionListTests {
    private func candidate(
        _ label: String, kind: CompletionKind = .key, detail: String? = nil, matched: [Range<Int>] = []
    ) -> CompletionCandidate {
        CompletionCandidate(
            id: label, label: label, insertText: label, kind: kind, detail: detail, matchedRanges: matched)
    }

    // MARK: Model

    @Test func theSelectionIsTheCandidateAtTheIndexWhenThereIsOne() {
        let model = SuggestionModel()
        #expect(model.selected == nil)
        model.candidates = [candidate("a"), candidate("b")]
        model.selectedIndex = 1
        #expect(model.selected?.label == "b")
        model.selectedIndex = 2
        #expect(model.selected == nil)
        model.selectedIndex = -1
        #expect(model.selected == nil)
    }

    @Test func aNewModelShowsDetailsAtTheNarrowestWidth() {
        let model = SuggestionModel()
        #expect(model.showsDetails)
        #expect(model.width == SuggestionViewController.minWidth)
    }

    // MARK: Sizes

    @Test func shortLabelsUseTheMinimumWidth() {
        #expect(SuggestionViewController.width(for: [candidate("a")]) == SuggestionViewController.minWidth)
        #expect(SuggestionViewController.width(for: []) == SuggestionViewController.minWidth)
    }

    @Test func longLabelsAreCappedAtTheMaximumWidth() {
        let long = candidate(String(repeating: "x", count: 200), detail: String(repeating: "y", count: 200))
        #expect(SuggestionViewController.width(for: [long]) == SuggestionViewController.maxWidth)
    }

    @Test func aDetailWidensTheCard() {
        let label = String(repeating: "k", count: 30)
        let plain = SuggestionViewController.width(for: [candidate(label)])
        let detailed = SuggestionViewController.width(for: [candidate(label, detail: "integer (0–100)")])
        #expect(detailed > plain)
    }

    @Test(arguments: [(0, 1), (1, 1), (5, 5), (8, 8), (50, 8)])
    func theListShowsOneToEightRows(count: Int, rows: Int) {
        #expect(SuggestionCard.listHeight(rows: count) == CGFloat(rows) * SuggestionViewController.rowHeight + 8)
    }

    // MARK: Rows

    @Test func everyKindHasAnIconThatExists() {
        for kind in [CompletionKind.key, .section, .value, .enumValue, .word] {
            #expect(NSImage(systemSymbolName: SuggestionRow.symbol(kind), accessibilityDescription: nil) != nil)
        }
    }

    @Test func kindsAreTintedByWhatTheyAre() {
        #expect(SuggestionRow.tint(.key) == .purple)
        #expect(SuggestionRow.tint(.section) == .blue)
        #expect(SuggestionRow.tint(.value) == .orange)
        #expect(SuggestionRow.tint(.enumValue) == .orange)
        #expect(SuggestionRow.tint(.word) == .secondary)
    }

    @Test func matchedLettersAreHighlighted() {
        let text = SuggestionRow.highlighted(candidate("view-distance", matched: [0..<4, 5..<6]))
        let bold = text.runs.filter { $0.foregroundColor != nil }.map { String(text[$0.range].characters) }
        #expect(bold == ["view", "d"])
        #expect(String(text.characters) == "view-distance")
    }

    @Test func rangesOutsideTheLabelAreSkipped() {
        let text = SuggestionRow.highlighted(candidate("abc", matched: [-1..<1, 2..<9, 1..<2]))
        let bold = text.runs.filter { $0.foregroundColor != nil }.map { String(text[$0.range].characters) }
        #expect(bold == ["b"])
    }

    @Test func multibyteLabelsAreHighlightedByCharacter() {
        let text = SuggestionRow.highlighted(candidate("日本語キー", matched: [3..<5]))
        let bold = text.runs.filter { $0.foregroundColor != nil }.map { String(text[$0.range].characters) }
        #expect(bold == ["キー"])
    }

    @Test func suggestionItemsAreIdentifiedByTheirCandidate() {
        #expect(SuggestionItem(candidate: candidate("motd")).id == "motd")
    }
}
