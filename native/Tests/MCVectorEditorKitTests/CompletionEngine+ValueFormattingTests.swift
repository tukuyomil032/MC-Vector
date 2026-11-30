// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Completion value formatting")
struct CompletionEngineValueFormattingTests {
    @Test func yamlValueCompletionPutsDefaultsFirstAndInsertsUnquotedValues() throws {
        let schema = try Fixtures.paperSchema()
        let entries = schema.entries
        let boolText = "settings:\n  enabled: "
        let boolResult = try #require(
            CompletionEngine.complete(
                text: boolText, cursor: (boolText as NSString).length,
                format: .yaml, schema: schema, entries: entries
            ))
        #expect(boolResult.candidates.prefix(2).map(\.label) == ["true", "false"])
        let trueCandidate = try #require(boolResult.candidates.first)
        #expect(trueCandidate.insertText == "true")
        #expect(applying(trueCandidate, from: boolResult, to: boolText) == "settings:\n  enabled: true")

        let enumText = "settings:\n  mode: "
        let enumResult = try #require(
            CompletionEngine.complete(
                text: enumText, cursor: (enumText as NSString).length,
                format: .yaml, schema: schema, entries: entries
            ))
        #expect(enumResult.candidates.prefix(4).map(\.label) == ["survival", "creative", "adventure", "spectator"])
        let defaultMode = try #require(enumResult.candidates.first)
        #expect(defaultMode.insertText == "survival")
        #expect(applying(defaultMode, from: enumResult, to: enumText) == "settings:\n  mode: survival")
    }

    @Test func jsonValueCompletionQuotesStringsButNotBooleansAndOmitsNumbers() throws {
        let entries = [
            SchemaEntry(path: "[].enabled", type: .bool, default: .bool(true), doc: Fixtures.doc),
            SchemaEntry(
                path: "[].mode", type: .enum, default: .string("survival"), values: ["survival", "creative"],
                doc: Fixtures.doc),
            SchemaEntry(path: "[].level", type: .int, min: 1, max: 4, doc: Fixtures.doc),
        ]
        let schema = Fixtures.schema(format: .json, entries: entries)
        let boolText = "[{\"enabled\": }]"
        let boolCursor = (boolText as NSString).range(of: "}").location
        let boolResult = try #require(
            CompletionEngine.complete(
                text: boolText, cursor: boolCursor, format: .json, schema: schema, entries: entries
            ))
        #expect(boolResult.candidates.prefix(2).map(\.label) == ["true", "false"])
        let trueCandidate = try #require(boolResult.candidates.first)
        #expect(applying(trueCandidate, from: boolResult, to: boolText) == "[{\"enabled\": true}]")

        let enumText = "[{\"mode\":\"\"}]"
        let emptyQuotes = (enumText as NSString).range(of: "\"\"")
        let enumCursor = emptyQuotes.location + 1
        let enumResult = try #require(
            CompletionEngine.complete(
                text: enumText, cursor: enumCursor, format: .json, schema: schema, entries: entries
            ))
        let survival = try #require(enumResult.candidates.first { $0.label == "survival" })
        #expect(applying(survival, from: enumResult, to: enumText) == "[{\"mode\":\"survival\"}]")

        let numberText = "[{\"level\": }]"
        let numberCursor = (numberText as NSString).range(of: "}").location
        let numericResult = CompletionEngine.complete(
            text: numberText, cursor: numberCursor, format: .json, schema: schema, entries: entries
        )
        #expect(numericResult?.candidates.isEmpty == true)
    }

    @Test func completionDetailOmitsSeparatorForMissingAndEmptyDefaults() throws {
        let cases: [DetailFormatCase] = [
            DetailFormatCase(
                format: .properties, boolPath: "enabled", stringPath: "motd",
                boolText: "enabled=", stringText: "motd="),
            DetailFormatCase(
                format: .yaml, boolPath: "enabled", stringPath: "motd",
                boolText: "enabled: ", stringText: "motd: "),
            DetailFormatCase(
                format: .toml, boolPath: "server.enabled", stringPath: "server.motd",
                boolText: "[server]\nenabled = ", stringText: "[server]\nmotd = "),
            DetailFormatCase(
                format: .json, boolPath: "[].enabled", stringPath: "[].motd",
                boolText: "[{\"enabled\": }]", stringText: "[{\"motd\": }]"),
        ]

        for item in cases {
            let schema = edgeCaseSchema(
                format: item.format,
                entries: [
                    SchemaEntry(path: item.boolPath, type: .bool, doc: edgeCaseDoc),
                    SchemaEntry(path: item.stringPath, type: .string, default: .string(""), doc: edgeCaseDoc),
                ])

            let boolResult = try #require(edgeCaseCompletion(item.boolText, format: item.format, schema: schema))
            #expect(boolResult.candidates.first?.detail == "bool")
            let stringResult = try #require(edgeCaseCompletion(item.stringText, format: item.format, schema: schema))
            #expect(stringResult.candidates.first?.detail == "string")
        }
    }

    @Test func yamlQuotedIfNeededHandlesAmbiguousScalarsAndUnicode() {
        let cases: [(String, String)] = [
            ("true", "\"true\""),
            ("25565", "\"25565\""),
            ("-option", "\"-option\""),
            (" leading", "\" leading\""),
            ("line # comment", "\"line # comment\""),
            ("key: value", "\"key: value\""),
            ("サーバー", "サーバー"),
        ]

        for (input, expected) in cases {
            #expect(CompletionEngine.yamlQuotedIfNeeded(input) == expected)
        }
    }

    @Test func encodedValueQuotesStringsByFormatAndKeepsScalarsPlain() {
        let stringEntry = SchemaEntry(path: "value", type: .string, doc: Fixtures.doc)
        let scalarEntry = SchemaEntry(path: "value", type: .bool, doc: Fixtures.doc)
        let expectations: [(ConfigFormat, String)] = [
            (.properties, "true"),
            (.yaml, "\"true\""),
            (.toml, "\"true\""),
            (.json, "\"true\""),
        ]

        for (format, expectedString) in expectations {
            #expect(CompletionEngine.encodedValue("true", entry: stringEntry, format: format) == expectedString)
            #expect(CompletionEngine.encodedValue("false", entry: scalarEntry, format: format) == "false")
        }
    }

    @Test func entryDetailHandlesNullEmptyAndNonemptyDefaults() {
        let missing = SchemaEntry(path: "value", type: .string, doc: Fixtures.doc)
        let null = SchemaEntry(path: "value", type: .string, default: .null, doc: Fixtures.doc)
        let empty = SchemaEntry(path: "value", type: .string, default: .string(""), doc: Fixtures.doc)
        let nonempty = SchemaEntry(path: "value", type: .string, default: .string("Hub"), doc: Fixtures.doc)

        #expect(CompletionEngine.entryDetail(missing) == "string")
        #expect(CompletionEngine.entryDetail(null) == "string")
        #expect(CompletionEngine.entryDetail(empty) == "string")
        #expect(CompletionEngine.entryDetail(nonempty) == "string · Hub")
    }

    @Test func numericAndNullHelpersRecognizeOnlyMatchingJSONCases() {
        #expect(CompletionEngine.isNumeric(.number(42)))
        #expect(!CompletionEngine.isNumeric(.string("42")))
        #expect(!CompletionEngine.isNumeric(.bool(true)))
        #expect(!CompletionEngine.isNumeric(.null))

        #expect(CompletionEngine.isNull(.null))
        #expect(!CompletionEngine.isNull(.number(0)))
        #expect(!CompletionEngine.isNull(.string("null")))
        #expect(!CompletionEngine.isNull(.bool(false)))
    }
}
