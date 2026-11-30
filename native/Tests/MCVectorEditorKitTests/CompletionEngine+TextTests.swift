// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Text fallback and cursor ranges")
struct CompletionEngineTextTests {
    @Test func schemaFreeWordFallbackExcludesCurrentWord() throws {
        let text = "alpha alphabet\nalp"
        let result = try #require(
            CompletionEngine.complete(
                text: text, cursor: (text as NSString).length,
                format: ConfigFormat.properties, schema: nil, entries: []
            ))
        let labels = result.candidates.map(\.label)
        #expect(labels.contains("alpha"))
        #expect(labels.contains("alphabet"))
        #expect(!labels.contains("alp"))

        let repeated = "alpha alpha\nalpha"
        let repeatedResult = try #require(
            CompletionEngine.complete(
                text: repeated, cursor: (repeated as NSString).length,
                format: ConfigFormat.properties, schema: nil, entries: []
            ))
        #expect(!repeatedResult.candidates.contains { $0.label == "alpha" })

        let shortWordText = "a ab abc alpha\n"
        let shortWordResult = try #require(
            CompletionEngine.complete(
                text: shortWordText, cursor: (shortWordText as NSString).length,
                format: ConfigFormat.properties, schema: nil, entries: []
            ))
        let shortWordLabels = Set(shortWordResult.candidates.map(\.label))
        #expect(!shortWordLabels.contains("a"))
        #expect(!shortWordLabels.contains("ab"))
        #expect(shortWordLabels.contains("abc"))
        #expect(shortWordLabels.contains("alpha"))

        let wholeDocument = "alpha\n" + String(repeating: "x", count: 4_096) + "\nalp"
        let wholeDocumentResult = try #require(
            CompletionEngine.complete(
                text: wholeDocument, cursor: (wholeDocument as NSString).length,
                format: ConfigFormat.properties, schema: nil, entries: []
            ))
        #expect(wholeDocumentResult.candidates.contains { $0.label == "alpha" })

        let partialCurrentWord = "alpha alphabet\nalphabet"
        let partialCursor = (partialCurrentWord as NSString).length - "abet".utf16.count
        let partialResult = try #require(
            CompletionEngine.complete(
                text: partialCurrentWord, cursor: partialCursor,
                format: ConfigFormat.properties, schema: nil, entries: []
            ))
        #expect(partialResult.prefix == "alph")
        #expect(partialResult.candidates.contains { $0.label == "alpha" })
        #expect(!partialResult.candidates.contains { $0.label == "alphabet" })
    }

    @Test func replacementRangeCoversSeparatorsQuotedJSONCRLFAndValues() {
        func context(range: NSRange, isValue: Bool = false) -> EditorCursorContext {
            EditorCursorContext(
                path: [], range: range, isValue: isValue, prefix: "", rawValue: nil,
                siblings: [], isHeader: false, isBlockScalar: false, line: 0)
        }

        let properties = "key=  value\r\nnext"
        #expect(
            CompletionEngine.replacementRange(
                text: properties, cursor: 3, format: .properties,
                context: context(range: NSRange(location: 0, length: 3)))
                == NSRange(location: 0, length: 6))

        let yaml = "key: value\r\nnext"
        #expect(
            CompletionEngine.replacementRange(
                text: yaml, cursor: 3, format: .yaml,
                context: context(range: NSRange(location: 0, length: 3)))
                == NSRange(location: 0, length: 5))

        let toml = "key = value\r\nnext"
        #expect(
            CompletionEngine.replacementRange(
                text: toml, cursor: 3, format: .toml,
                context: context(range: NSRange(location: 0, length: 3)))
                == NSRange(location: 0, length: 6))

        let json = "\"key\"  : 1,\r\n\"other\": 2"
        #expect(
            CompletionEngine.replacementRange(
                text: json, cursor: 5, format: .json,
                context: context(range: NSRange(location: 0, length: 5)))
                == NSRange(location: 0, length: 9))

        let jsonWithoutSameLineSeparator = "\"key\"\r\n\"other\": 2"
        #expect(
            CompletionEngine.replacementRange(
                text: jsonWithoutSameLineSeparator, cursor: 5, format: .json,
                context: context(range: NSRange(location: 0, length: 5)))
                == NSRange(location: 0, length: 5))

        #expect(
            CompletionEngine.replacementRange(
                text: "key: value", cursor: 5, format: .yaml,
                context: context(range: NSRange(location: 5, length: 5), isValue: true))
                == NSRange(location: 5, length: 5))
    }

    @Test func wordRangeClampsUTF16CursorAndIncludesUnicodeUnits() {
        let text = "\talpha-βeta_😀X suffix"
        let source = text as NSString
        let token = source.range(of: "alpha-βeta_😀X")
        let emoji = source.range(of: "😀")

        #expect(CompletionEngine.wordRange(text: text, cursor: emoji.location + 1) == token)
        #expect(CompletionEngine.wordRange(text: text, cursor: -10) == NSRange(location: 0, length: 0))
        #expect(
            CompletionEngine.wordRange(text: text, cursor: source.length + 10)
                == source.range(of: "suffix"))
    }

    @Test func yamlSectionInsertionAddsTwoSpacesAndIgnoresTabsAsIndentation() {
        let spaces = "  parent"
        #expect(
            CompletionEngine.yamlSectionInsertion(
                "child", text: spaces, cursor: (spaces as NSString).length)
                == "child:\n    ")

        let tab = "\tparent"
        #expect(
            CompletionEngine.yamlSectionInsertion(
                "child", text: tab, cursor: (tab as NSString).length)
                == "child:\n  ")
    }
}
