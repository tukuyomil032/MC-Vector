// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Document format dispatch")
struct DocumentContextDispatchTests {
    @Test func dispatchesCursorAndOccurrenceParsingForEveryFormat() {
        let samples: [(ConfigFormat, String, Int?)] = [
            (.properties, "server-port=25565", nil),
            (.yaml, "server-port: 25565", nil),
            (.toml, "server-port = 25565", nil),
            (.json, "{\"server-port\": 25565}", 18),
        ]
        for (format, text, cursorOverride) in samples {
            let cursor = cursorOverride ?? (text as NSString).length
            #expect(DocumentContext.at(text: text, cursor: cursor, format: format) != nil)
            #expect(!DocumentContext.occurrences(text: text, format: format).isEmpty)
        }
    }

    @Test func pathMatchingUsesExactDepthAndWildcards() {
        let entries = [
            SchemaEntry(path: "world-settings.*.difficulty", type: .string, doc: Fixtures.doc),
            SchemaEntry(path: "world-settings.default", type: .section, doc: Fixtures.doc),
        ]
        let match = DocumentContext.matchingEntry(
            path: ["world-settings", "survival", "difficulty"], format: .yaml, entries: entries)

        #expect(match?.path == "world-settings.*.difficulty")
        #expect(
            DocumentContext.matchingEntry(
                path: ["world-settings", "survival"], format: .yaml, entries: entries) == nil)
        #expect(DocumentContext.pathSegments("server.port", format: .properties) == ["server.port"])
        #expect(DocumentContext.pathSegments("server.port", format: .toml) == ["server", "port"])
        #expect(DocumentContext.entryPath(entries[0], format: .json) == ["world-settings", "*", "difficulty"])
        #expect(DocumentContext.schemaPrefixMatches(["root", "*"], actual: ["root", "child"]))
        #expect(!DocumentContext.schemaPrefixMatches(["root"], actual: ["root", "child"]))
        #expect(!DocumentContext.schemaPrefixMatches(["root", "wrong"], actual: ["root", "child"]))
    }

    @Test func quoteAndEscapeHelpersKeepSupportedAndUnknownEscapes() {
        #expect(DocumentContext.stripQuotes("\"line\\nnext\"") == "line\nnext")
        #expect(DocumentContext.stripQuotes("'it''s' ") == "'it''s' ")
        #expect(DocumentContext.stripQuotes("'it''s'") == "it's")
        #expect(DocumentContext.stripQuotes("\"unclosed") == "\"unclosed")
        #expect(DocumentContext.decodeEscapes("a\\tb\\q\\") == "a\tb\\q\\")
        #expect(DocumentContext.unquotedPrefix(" \"a\\n ") == "a\n")
        #expect(DocumentContext.unquotedPrefix("'quoted'") == "quoted")
        // An escaped closing quote is typed text; an even run of backslashes closes the string.
        #expect(DocumentContext.unquotedPrefix("\"a\\\"") == "a\"")
        #expect(DocumentContext.unquotedPrefix("\"a\\\\\"") == "a\\")
        #expect(DocumentContext.unquotedPrefix("\"a\\\\\\\"") == "a\\\"")
    }

    @Test func rangeStringWhitespaceAndLineNumberHelpersClampInputs() {
        let source = "\talpha\nβ" as NSString
        #expect(
            DocumentContext.trimmedRange(source, NSRange(location: 0, length: 6)) == NSRange(location: 1, length: 5))
        #expect(
            DocumentContext.trimmedRange(source, NSRange(location: -2, length: 4)) == NSRange(location: 1, length: 1))
        #expect(DocumentContext.string(source, NSRange(location: 6, length: 90)) == "\nβ")
        #expect(DocumentContext.string(source, NSRange(location: -1, length: 2)).isEmpty)
        #expect(DocumentContext.isWhitespace(0x20))
        #expect(DocumentContext.isWhitespace(0x09))
        #expect(DocumentContext.isWhitespace(0x0A))
        #expect(!DocumentContext.isWhitespace(0xA0))
        #expect(DocumentContext.lineNumber(source, before: 0) == 1)
        #expect(DocumentContext.lineNumber(source, before: source.length + 10) == 2)
    }
}
