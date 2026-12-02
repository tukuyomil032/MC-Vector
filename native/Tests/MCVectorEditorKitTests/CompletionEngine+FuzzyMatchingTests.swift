// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Fuzzy matching and ranking")
struct CompletionEngineFuzzyMatchingTests {
    @Test func fuzzyMatchReturnsScoreAndMatchedRanges() throws {
        let match = try #require(CompletionEngine.fuzzyMatch(query: "pmax", label: "player-max-players"))
        #expect(match.score > 0)
        #expect(match.ranges == [0..<1, 7..<10])
        #expect(CompletionEngine.fuzzyMatch(query: "xyz", label: "player-max-players")?.score == nil)
    }

    @Test func fuzzyMatchRanksPrefixBeforeBoundaryBeforeSubsequenceAndHandlesUnicode() throws {
        let prefix = try #require(CompletionEngine.fuzzyMatch(query: "pla", label: "player-limit"))
        let boundary = try #require(CompletionEngine.fuzzyMatch(query: "pla", label: "server-player"))
        let subsequence = try #require(CompletionEngine.fuzzyMatch(query: "pla", label: "p---l---a"))
        #expect(prefix.score > boundary.score)
        #expect(boundary.score > subsequence.score)

        let uppercase = try #require(CompletionEngine.fuzzyMatch(query: "MAX", label: "max-players"))
        #expect(uppercase.ranges == [0..<3])
        let accented = try #require(CompletionEngine.fuzzyMatch(query: "é", label: "café"))
        #expect(accented.ranges == [3..<4])

        let emptySchema = Fixtures.schema(format: .yaml, entries: [])
        let emptyResult = CompletionEngine.complete(
            text: "", cursor: 0, format: .yaml, schema: emptySchema, entries: [])
        #expect(emptyResult?.candidates.isEmpty == true)
    }

    @Test func fuzzyHelpersHandleEmptyInputsBoundariesAndMergedRanges() {
        let emptyQuery = CompletionEngine.fuzzyMatch(query: "", label: "label")
        #expect(emptyQuery?.score == 0)
        #expect(emptyQuery?.ranges.isEmpty == true)
        #expect(CompletionEngine.fuzzyMatch(query: "label", label: "")?.score == nil)

        #expect(CompletionEngine.boundaryIndices(in: Array("playerLimit")) == [0, 6])
        #expect(CompletionEngine.boundaryIndices(in: Array("v2Server")) == [0, 2])
        #expect(CompletionEngine.boundaryIndices(in: Array("max-players")) == [0, 4])

        #expect(CompletionEngine.mergedRanges([]).isEmpty)
        #expect(CompletionEngine.mergedRanges([1, 2, 4, 6, 7]) == [1..<3, 4..<5, 6..<8])
        #expect(CompletionEngine.fold("É") == "e")
        #expect(CompletionEngine.fold("A") == "a")
    }
}
