// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Document cursor contexts")
struct DocumentContextCursorTests {
    @Test func assignmentSeparatorIgnoresSeparatorsInsideQuotedKeysAndValues() {
        let source = "name=\"literal: equals=still\" : value" as NSString
        let range = NSRange(location: 0, length: source.length)
        let equals = source.range(of: "=").location
        let laterColon = source.range(of: ":", options: .backwards).location

        #expect(DocumentContext.assignmentSeparator(source, in: range, allowed: [0x3D]) == equals)
        #expect(DocumentContext.assignmentSeparator(source, in: range, allowed: [0x3A]) == laterColon)
        let quotedColon = "\"key:part\" value" as NSString
        #expect(
            DocumentContext.assignmentSeparator(
                quotedColon, in: NSRange(location: 0, length: quotedColon.length), allowed: [0x3A]) == nil)
    }

    @Test func yamlSeparatorRequiresAnUnquotedKeyBoundary() {
        let yaml = "\"key:part\": value" as NSString
        let valid = NSRange(location: 0, length: yaml.length)

        #expect(DocumentContext.yamlSeparator(yaml, in: valid) == yaml.range(of: ":", options: .backwards).location)
        #expect(DocumentContext.yamlSeparator("url:http" as NSString, in: NSRange(location: 0, length: 8)) == nil)
        #expect(DocumentContext.yamlSeparator("key:" as NSString, in: NSRange(location: 0, length: 4)) == 3)
        #expect(DocumentContext.yamlSeparator("value:part" as NSString, in: NSRange(location: 0, length: 10)) == nil)
    }

    @Test func commentRangesRespectFormatMarkersQuotesAndEscapes() {
        let properties = "  ! disabled" as NSString
        let propertyLine = NSRange(location: 0, length: properties.length)
        let inline = "motd=hello # literal" as NSString
        let yaml = "key: value # comment" as NSString
        let toml = "key = \"# literal\" # comment" as NSString

        #expect(DocumentContext.uncommentedRange(properties, propertyLine, mode: .properties).length == 2)
        #expect(
            DocumentContext.uncommentedRange(inline, NSRange(location: 0, length: inline.length), mode: .properties)
                .length == inline.length)
        #expect(
            DocumentContext.uncommentedRange(yaml, NSRange(location: 0, length: yaml.length), mode: .yaml).length == 11)
        #expect(
            DocumentContext.uncommentedRange(toml, NSRange(location: 0, length: toml.length), mode: .toml).length
                == toml.range(of: "# comment").location)
        #expect(DocumentContext.isLinePrefixWhitespace(properties, range: propertyLine, through: 2))
        #expect(
            !DocumentContext.isLinePrefixWhitespace(
                inline, range: NSRange(location: 0, length: inline.length), through: 5))
    }

    @Test func cursorContextsSeparatePropertiesKeysValuesAndComments() {
        let keyText = " motd = hello world"
        let source = keyText as NSString
        let line = DocumentContext.sourceLine(source, at: source.length)
        let keyCursor = source.range(of: "motd").location + 2
        let key = DocumentContext.propertiesContext(source, line: line, cursor: keyCursor)
        let value = DocumentContext.propertiesContext(source, line: line, cursor: source.length)
        let fullComment = "# note" as NSString
        let commentLine = DocumentContext.sourceLine(fullComment, at: 4)
        let inlineHash = "motd=hello world # literal" as NSString
        let inlineHashLine = DocumentContext.sourceLine(inlineHash, at: inlineHash.length)
        let inlineHashContext = DocumentContext.propertiesContext(
            inlineHash, line: inlineHashLine, cursor: inlineHash.length)

        #expect(key?.path.isEmpty == true)
        #expect(key?.prefix == "mo")
        #expect(key?.isValue == false)
        #expect(value?.path == ["motd"])
        #expect(value?.prefix == "hello world")
        #expect(value?.rawValue == "hello world")
        #expect(DocumentContext.cursorInComment(fullComment, line: commentLine, cursor: 4, format: .properties))
        #expect(inlineHashContext?.prefix == "hello world # literal")
        #expect(inlineHashContext?.rawValue == "hello world # literal")
        #expect(
            !DocumentContext.cursorInComment(
                inlineHash, line: inlineHashLine, cursor: inlineHash.length, format: .properties))
        #expect(
            !DocumentContext.cursorInComment(
                source, line: line, cursor: source.range(of: "hello").location + 2, format: .properties))
        #expect(
            DocumentContext.cursorInComment(
                "value # note" as NSString, line: DocumentContext.sourceLine("value # note" as NSString, at: 11),
                cursor: 11, format: .yaml))
        #expect(
            !DocumentContext.cursorInComment(
                "{\"x\": 1}" as NSString, line: DocumentContext.sourceLine("{\"x\": 1}" as NSString, at: 8), cursor: 8,
                format: .json))
        #expect(commentLine.range == NSRange(location: 0, length: 6))
    }

    @Test func yamlAndTomlContextsTrackAncestorsHeadersAndBlockValues() {
        let yamlText = "root:\n  child: value"
        let yaml = yamlText as NSString
        let yamlValue = DocumentContext.yamlContext(
            yaml, line: DocumentContext.sourceLine(yaml, at: yaml.length), cursor: yaml.length)
        let yamlKeyText = "root:\n  ch"
        let yamlKey = DocumentContext.yamlContext(
            yamlKeyText as NSString,
            line: DocumentContext.sourceLine(yamlKeyText as NSString, at: (yamlKeyText as NSString).length),
            cursor: (yamlKeyText as NSString).length)
        let blockText = "description: |\n  multiline"
        let blockSource = blockText as NSString
        let block = DocumentContext.yamlContext(
            blockSource, line: DocumentContext.sourceLine(blockSource, at: blockSource.length),
            cursor: blockSource.length)
        let tomlText = "[[servers.production]]\nname = \"hub\""
        let toml = tomlText as NSString
        let header = DocumentContext.tomlContext(
            toml, line: DocumentContext.sourceLine(toml, at: 5), cursor: 5)
        let value = DocumentContext.tomlContext(
            toml, line: DocumentContext.sourceLine(toml, at: toml.length), cursor: toml.length)

        #expect(yamlValue?.path == ["root", "child"])
        #expect(yamlValue?.rawValue == "value")
        #expect(yamlKey?.path == ["root"])
        #expect(yamlKey?.isValue == false)
        #expect(block?.isBlockScalar == true)
        #expect(header?.isHeader == true)
        #expect(value?.path == ["servers", "production", "[]", "name"])
        #expect(value?.rawValue == "\"hub\"")
    }

    @Test func emptyCaretRangesPreserveCursorAndNonemptyRanges() {
        #expect(
            DocumentContext.caretRangeWhenEmpty(NSRange(location: 4, length: 0), cursor: 7)
                == NSRange(location: 7, length: 0))
        #expect(
            DocumentContext.caretRangeWhenEmpty(NSRange(location: 4, length: 2), cursor: 7)
                == NSRange(location: 4, length: 2))
    }
}
