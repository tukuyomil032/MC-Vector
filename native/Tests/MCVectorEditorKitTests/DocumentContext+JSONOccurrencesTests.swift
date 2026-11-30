// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("JSON occurrence parsing")
struct DocumentContextJSONOccurrencesTests {
    @Test func jsonCompletionUsesArrayObjectElementSchema() throws {
        let store = try Fixtures.store()
        let schema = try #require(store.schema(forRelativePath: "ops.json", software: "Paper", version: nil))
        let text = "[\n  {\n    \"u"
        let result = try #require(
            CompletionEngine.complete(
                text: text, cursor: (text as NSString).length,
                format: .json, schema: schema, entries: schema.entries
            ))
        #expect(result.candidates.contains { $0.label == "uuid" })
        let uuid = try #require(result.candidates.first { $0.entry?.path == "[].uuid" })
        #expect(applying(uuid, from: result, to: text) == "[\n  {\n    \"uuid\": ")

        let existingKey = "[{\"u\": 2}]"
        let existingKeyCursor = (existingKey as NSString).range(of: "\"u\"").location + 2
        let existingKeyResult = try #require(
            CompletionEngine.complete(
                text: existingKey, cursor: existingKeyCursor,
                format: .json, schema: schema, entries: schema.entries
            ))
        let existingUUID = try #require(existingKeyResult.candidates.first { $0.entry?.path == "[].uuid" })
        #expect(applying(existingUUID, from: existingKeyResult, to: existingKey) == "[{\"uuid\": 2}]")
    }

    @Test func jsonOccurrencesTrackNestedPathsRangesLinesAndDuplicateScope() throws {
        let text = "{\n  \"user.id\": 1,\n  \"user.id\": 2,\n  \"items\": [{\"user.id\": 3}]\n}"
        let source = text as NSString
        let occurrences = DocumentContext.occurrences(text: text, format: .json)
        let rootIDs = occurrences.filter { $0.path == ["user.id"] }
        let nestedID = try #require(occurrences.first { $0.path == ["items", "[]", "user.id"] })

        #expect(rootIDs.count == 2)
        #expect(rootIDs[0].isDuplicate == false)
        #expect(rootIDs[1].isDuplicate)
        #expect(rootIDs.map(\.line) == [1, 2])
        #expect(DocumentContext.string(source, rootIDs[0].keyRange) == "\"user.id\"")
        #expect(DocumentContext.string(source, rootIDs[1].valueRange) == "2")
        #expect(nestedID.isDuplicate == false)
        #expect(nestedID.line == 3)
    }

    @Test func jsonParserEmitsContainerAndPrimitiveOccurrences() {
        let text = "{\"nested\": {\"enabled\": true}, \"items\": [1, null]}"
        let source = text as NSString
        var parser = JSONDocumentParser(source: source)
        let occurrences = parser.occurrences()

        #expect(occurrences.contains { $0.path == ["nested", "enabled"] && $0.rawValue == "true" })
        let nested = occurrences.first { $0.path == ["nested"] }
        #expect(nested?.rawValue == "")
        #expect(nested.map { DocumentContext.string(source, $0.valueRange) } == "{\"enabled\": true}")
        #expect(occurrences.contains { $0.path == ["items", "[]"] && $0.rawValue == "1" })
        #expect(occurrences.contains { $0.path == ["items", "[]"] && $0.rawValue == "null" })
        let items = occurrences.first { $0.path == ["items"] }
        #expect(items?.rawValue == "")
        #expect(items.map { DocumentContext.string(source, $0.valueRange) } == "[1, null]")
        #expect(
            occurrences.allSatisfy {
                $0.valueRange.location >= 0 && NSMaxRange($0.valueRange) <= source.length
            })
    }
}
