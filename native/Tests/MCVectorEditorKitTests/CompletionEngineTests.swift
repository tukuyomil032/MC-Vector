// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Editor completion entry points")
struct CompletionEngineTests {
    @Test func propertiesCompletionSuggestsKeysAndEnumValues() throws {
        let store = try Fixtures.store()
        let schema = try #require(
            store.schema(forRelativePath: "server.properties", software: "vanilla", version: "1.21.10"))
        let entries = store.entries(of: schema, version: "1.21.10")

        let keyResult = try #require(
            CompletionEngine.complete(
                text: "mo", cursor: 2, format: .properties, schema: schema, entries: entries
            ))
        #expect(keyResult.candidates.contains { $0.label == "motd" })

        let valueText = "gamemode=sur"
        let valueResult = try #require(
            CompletionEngine.complete(
                text: valueText, cursor: (valueText as NSString).length,
                format: .properties, schema: schema, entries: entries
            ))
        #expect(valueResult.prefix == "sur")
        #expect(valueResult.candidates.contains { $0.label == "survival" && $0.insertText == "survival" })

        let motd = try #require(keyResult.candidates.first { $0.entry?.path == "motd" })
        #expect(applying(motd, from: keyResult, to: "mo") == "motd=")

        let existingAssignment = "mo=hello"
        let assignmentResult = try #require(
            CompletionEngine.complete(
                text: existingAssignment, cursor: 2,
                format: .properties, schema: schema, entries: entries
            ))
        let assignmentMotd = try #require(assignmentResult.candidates.first { $0.entry?.path == "motd" })
        #expect(applying(assignmentMotd, from: assignmentResult, to: existingAssignment) == "motd=hello")
    }

    @Test func optionalFormatNilUsesPlainTextWordFallback() throws {
        let text = "hello\nhelpful\nhelium\nhel"
        let result = try #require(
            CompletionEngine.complete(
                text: text, cursor: (text as NSString).length, format: nil))

        #expect(result.prefix == "hel")
        #expect(result.replaceRange == NSRange(location: (text as NSString).length - 3, length: 3))
        #expect(result.candidates.allSatisfy { $0.kind == .word })
        #expect(Set(result.candidates.map(\.label)) == ["hello", "helpful", "helium"])
    }

    @Test func nilFormatClampsCursorsToDocumentBounds() throws {
        let text = "alpha alpine"
        let beforeStart = try #require(CompletionEngine.complete(text: text, cursor: -10, format: nil))
        let afterEnd = try #require(CompletionEngine.complete(text: text, cursor: 100, format: nil))

        #expect(beforeStart.prefix.isEmpty)
        #expect(beforeStart.replaceRange == NSRange(location: 0, length: 5))
        #expect(afterEnd.prefix == "alpine")
        #expect(afterEnd.replaceRange == NSRange(location: 6, length: 6))
    }

    @Test func closedJSONReturnsWordFallbackOnlyWithoutSchema() throws {
        let text = "{\"name\": 1}"
        let cursor = (text as NSString).length
        let entries = [SchemaEntry(path: "name", type: .string, doc: Fixtures.doc)]
        let schema = Fixtures.schema(format: .json, entries: entries)

        let schemaResult = CompletionEngine.complete(
            text: text, cursor: cursor, format: .json, schema: schema, entries: entries)
        let fallback = try #require(
            CompletionEngine.complete(
                text: text, cursor: cursor, format: .json, schema: nil, entries: []))

        #expect(schemaResult == nil)
        #expect(fallback.candidates.contains { $0.label == "name" && $0.kind == .word })
    }

    @Test func completionIsSuppressedInsideComments() {
        let text = "settings: # comment"
        let result = CompletionEngine.complete(
            text: text, cursor: (text as NSString).length, format: .yaml, schema: nil, entries: [])

        #expect(result == nil)
    }

    @Test func completionIsSuppressedInsideYAMLBlockScalars() {
        let text = "description: |\n  multiline text"
        let result = CompletionEngine.complete(
            text: text, cursor: (text as NSString).length, format: .yaml, schema: nil, entries: [])

        #expect(result == nil)
    }

    @Test func completionCandidateAndResultInitializersUseDefaultsAndEquatableValues() {
        let candidate = CompletionCandidate(id: "key:name", label: "name", insertText: "name", kind: .key)
        let sameCandidate = CompletionCandidate(id: "key:name", label: "name", insertText: "name", kind: .key)
        let result = CompletionResult(
            replaceRange: NSRange(location: 0, length: 2), prefix: "na", candidates: [candidate])
        let sameResult = CompletionResult(
            replaceRange: NSRange(location: 0, length: 2), prefix: "na", candidates: [sameCandidate])

        #expect(candidate.detail == nil)
        #expect(candidate.entry == nil)
        #expect(candidate.matchedRanges.isEmpty)
        #expect(candidate.score == 0)
        #expect(candidate == sameCandidate)
        #expect(result == sameResult)
    }
}
