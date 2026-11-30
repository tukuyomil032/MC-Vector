// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

enum Fixtures {
    static let doc = LocalizedText(en: "Fixture text.", ja: "テスト用の説明です。")

    static func store() throws -> SchemaStore {
        try SchemaStore(directory: fixtureDirectory)
    }

    static func paperSchema() throws -> ConfigSchema {
        try #require(
            store().schema(
                forRelativePath: "config/paper-global.yml", software: "paper", version: "1.21.4"
            ))
    }

    static func schema(format: ConfigFormat, entries: [SchemaEntry]) -> ConfigSchema {
        ConfigSchema(
            id: "test-\(format.rawValue)", title: "Test", format: format,
            files: ["test.\(format.rawValue)"], software: ["paper"],
            sources: ["https://example.invalid/test"], entries: entries
        )
    }

    private static var fixtureDirectory: URL {
        Bundle.module.resourceURL!.appendingPathComponent("Fixtures", isDirectory: true)
    }
}

func applying(_ edit: TextEdit, to text: String) -> String {
    (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
}

func applying(_ candidate: CompletionCandidate, from result: CompletionResult, to text: String) -> String {
    (text as NSString).replacingCharacters(in: result.replaceRange, with: candidate.insertText)
}

let edgeCaseDoc = LocalizedText(en: "Fixture.", ja: "テスト用。")

struct PrefixFormatCase {
    let format: ConfigFormat
    let boolPath: String
    let enumPath: String
    let stringPath: String
    let boolText: String
    let enumText: String
    let stringText: String
    let boolNoMatchText: String
    let enumNoMatchText: String
}

struct DetailFormatCase {
    let format: ConfigFormat
    let boolPath: String
    let stringPath: String
    let boolText: String
    let stringText: String
}

func edgeCaseSchema(format: ConfigFormat, entries: [SchemaEntry]) -> ConfigSchema {
    ConfigSchema(
        id: "edge-case-\(format.rawValue)", title: "Edge case", format: format,
        files: ["edge-case.\(format.rawValue)"], software: ["paper"],
        sources: ["https://example.invalid/edge-case"], entries: entries)
}

func edgeCaseCompletion(
    _ text: String, format: ConfigFormat, schema: ConfigSchema, cursor: Int? = nil
) -> CompletionResult? {
    let source = text as NSString
    let inferredCursor: Int
    if format == .json {
        let closingBrace = source.range(of: "}", options: .backwards)
        inferredCursor = closingBrace.location == NSNotFound ? source.length : closingBrace.location
    } else {
        inferredCursor = source.length
    }
    return CompletionEngine.complete(
        text: text, cursor: cursor ?? inferredCursor,
        format: format, schema: schema, entries: schema.entries)
}

func expectEmptyValueCompletion(
    _ text: String, format: ConfigFormat, schema: ConfigSchema, cursor: Int? = nil
) throws {
    let source = text as NSString
    let offset = cursor ?? source.length
    let result = try #require(edgeCaseCompletion(text, format: format, schema: schema, cursor: offset))

    #expect(result.prefix.isEmpty)
    #expect(result.replaceRange == NSRange(location: offset, length: 0))
    #expect(result.candidates.map(\.label) == ["true", "false"])
}

func expectQuotedEmptyDiagnostics(_ text: String, format: ConfigFormat, entries: [SchemaEntry]) {
    let diagnostics = Validator.diagnostics(text: text, format: format, entries: entries)
    #expect(containsTypeMismatch(diagnostics, path: "enabled", expected: .bool))
    #expect(containsTypeMismatch(diagnostics, path: "port", expected: .int))
}

func expectNoMatchValues(
    _ text: String, format: ConfigFormat, schema: ConfigSchema, expectedLabels: [String]
) throws {
    let result = try #require(edgeCaseCompletion(text, format: format, schema: schema))
    #expect(result.candidates.map(\.label) == expectedLabels)
    #expect(result.candidates.allSatisfy { $0.matchedRanges.isEmpty })
}

func containsTypeMismatch(_ diagnostics: [Diagnostic], path: String, expected: ValueType) -> Bool {
    diagnostics.contains { diagnostic in
        guard diagnostic.path == path,
            case .typeMismatch(let actualType) = diagnostic.kind
        else { return false }
        return actualType == expected
    }
}
