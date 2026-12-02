// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("YAML cursor and occurrence parsing")
struct DocumentContextYAMLTests {
    @Test func yamlCompletionRespectsNestedAndWildcardPaths() throws {
        let schema = try Fixtures.paperSchema()
        let entries = schema.entries
        let text = "settings:\n  "
        let result = try #require(
            CompletionEngine.complete(
                text: text, cursor: (text as NSString).length,
                format: .yaml, schema: schema, entries: entries
            ))
        let labels = Set(result.candidates.map(\.label))
        #expect(labels.contains("enabled"))
        #expect(labels.contains("mode"))
        #expect(labels.contains("max-players"))
        #expect(!labels.contains("other"))
        #expect(!labels.contains("verbose"))
        #expect(result.candidates.map(\.label) == ["enabled", "mode", "max-players", "advanced", "retired", "modern"])

        let enabled = try #require(result.candidates.first { $0.entry?.path == "settings.enabled" })
        #expect(applying(enabled, from: result, to: text) == "settings:\n  enabled: ")

        let existingSeparator = "settings:\n  en: false"
        let separatorResult = try #require(
            CompletionEngine.complete(
                text: existingSeparator,
                cursor: (existingSeparator as NSString).range(of: "en").location + 2,
                format: .yaml, schema: schema, entries: entries
            ))
        let separatorCandidate = try #require(separatorResult.candidates.first { $0.entry?.path == "settings.enabled" })
        #expect(
            applying(separatorCandidate, from: separatorResult, to: existingSeparator) == "settings:\n  enabled: false")

        let section = try #require(result.candidates.first { $0.entry?.path == "settings.advanced" })
        #expect(applying(section, from: result, to: text) == "settings:\n  advanced:\n    ")

        let wildcardText = "world-settings:\n  survival:\n    "
        let wildcardResult = try #require(
            CompletionEngine.complete(
                text: wildcardText, cursor: (wildcardText as NSString).length,
                format: .yaml, schema: schema, entries: entries
            ))
        let wildcardLabels = Set(wildcardResult.candidates.map(\.label))
        #expect(wildcardLabels.contains("verbose"))
        #expect(wildcardLabels.contains("difficulty"))
        #expect(!wildcardLabels.contains("enabled"))
    }

    @Test func yamlCompletionUsesUTF16CursorAndSkipsCommentsAndBlockScalars() throws {
        let schema = try Fixtures.paperSchema()
        let entries = schema.entries
        let text = "# 🌲 server note\nsettings:\n  en"
        let utf16Cursor = (text as NSString).length
        let result = try #require(
            CompletionEngine.complete(
                text: text, cursor: utf16Cursor, format: .yaml, schema: schema, entries: entries
            ))
        #expect(result.candidates.contains { $0.label == "enabled" })

        let comment = "settings:\n  # en"
        let commentResult = CompletionEngine.complete(
            text: comment, cursor: (comment as NSString).length,
            format: .yaml, schema: schema, entries: entries
        )
        #expect(commentResult.map { $0.candidates.isEmpty } ?? true)

        let blockScalar = "settings:\n  description: |\n    en"
        let blockResult = CompletionEngine.complete(
            text: blockScalar, cursor: (blockScalar as NSString).length,
            format: .yaml, schema: schema, entries: entries
        )
        #expect(blockResult.map { $0.candidates.isEmpty } ?? true)
    }

    @Test func yamlBlockMarkersAndSiblingPatternsCoverQuotedAndSpecialNames() throws {
        #expect(DocumentContext.isYAMLBlockMarker("|"))
        #expect(DocumentContext.isYAMLBlockMarker(">-2"))
        #expect(!DocumentContext.isYAMLBlockMarker("value"))
        #expect(!DocumentContext.isYAMLBlockMarker("|x"))

        let candidates: Set<String> = ["simple", "two words", "quoted'key", "line\nfeed"]
        let pattern = DocumentContext.yamlSiblingPattern(candidates, indentation: 2)
        #expect(pattern != nil)
        #expect(DocumentContext.yamlSiblingPattern([], indentation: 2) == nil)
        let regex = try #require(pattern.flatMap { try? NSRegularExpression(pattern: "(?m)^  " + $0 + ":") })
        for key in candidates {
            let literal = key.replacingOccurrences(of: "\n", with: "\\n")
            #expect(
                regex.firstMatch(
                    in: "  \"\(literal)\": value",
                    range: NSRange(location: 0, length: ("  \"\(literal)\": value" as NSString).length)) != nil)
        }
    }

    @Test func yamlSiblingNamesRespectIndentationCommentsAndBlockBoundaries() {
        let text = "root:\n  enabled: true\n  mode: safe\n  # commented: safe\n  mo\nother:\n  enabled: false"
        let source = text as NSString
        let partialKey = source.range(of: "  mo", options: .backwards)
        let cursor = partialKey.location + ("  mo" as NSString).length
        let names = DocumentContext.yamlSiblingNames(text: text, cursor: cursor, candidates: ["enabled", "mode"])

        #expect(names == ["enabled", "mode"])
        #expect(DocumentContext.yamlSiblingNames(text: text, cursor: cursor, candidates: []).isEmpty)
        let line = DocumentContext.sourceLine(source, at: cursor)
        #expect(
            DocumentContext.yamlSiblingRegionEnd(text, source: source, after: line, indentation: 2)
                == source.range(of: "other:").location)
    }

    @Test func yamlAncestorAndIndentationHelpersHandleRootAndSiblingDepths() {
        let source = "root:\n  child:\n    grandchild:\n      key"
        let nsSource = source as NSString
        let keyStart = nsSource.range(of: "      key").location
        let ancestors = DocumentContext.yamlAncestors(nsSource, before: keyStart, indentation: 6)
        let root = DocumentContext.yamlAncestors(nsSource, before: 0, indentation: 0)
        let keyLine = DocumentContext.sourceLine(nsSource, at: keyStart)

        #expect(ancestors.names == ["root", "child", "grandchild"])
        #expect(ancestors.blockStart == nsSource.range(of: "    grandchild:").location)
        #expect(root.names.isEmpty)
        #expect(root.blockStart == 0)
        #expect(DocumentContext.indentationWidth(nsSource, keyLine.range) == 6)
        #expect(DocumentContext.yamlBlockScalarContainsCursor("key: |\n  text" as NSString, before: 7, indentation: 2))
        #expect(!DocumentContext.yamlBlockScalarContainsCursor("key: |\ntext" as NSString, before: 7, indentation: 0))
    }
}
