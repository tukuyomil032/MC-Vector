// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@Suite("Document hover targets")
struct DocumentAnalyzerTests {
    @Test func hoverTargetFindsKeyAndValueWithUTF16Offsets() throws {
        let schema = try Fixtures.paperSchema()
        let text = "# 🍄 note\nsettings:\n  enabled: true\n"
        let source = text as NSString
        let keyRange = source.range(of: "enabled")
        let key = try #require(
            DocumentAnalyzer.hoverTarget(
                text: text, offset: keyRange.location + 2, format: .yaml, entries: schema.entries
            ))
        #expect(key.path == "settings.enabled")
        #expect(!key.isValue)
        #expect(key.range == keyRange)

        let valueRange = source.range(of: "true")
        let value = try #require(
            DocumentAnalyzer.hoverTarget(
                text: text, offset: valueRange.location + 1, format: .yaml, entries: schema.entries
            ))
        #expect(value.path == "settings.enabled")
        #expect(value.isValue)
    }

    @Test func hoverTargetResolvesPropertiesTomlAndJSONEntries() throws {
        let propertiesStore = try Fixtures.store()
        let propertiesSchema = try #require(
            propertiesStore.schema(
                forRelativePath: "server.properties", software: "paper", version: nil
            ))
        let propertiesText = "gamemode=survival"
        let propertiesSource = propertiesText as NSString
        let propertyValue = propertiesSource.range(of: "survival")
        let propertyHover = try #require(
            DocumentAnalyzer.hoverTarget(
                text: propertiesText, offset: propertyValue.location + 1,
                format: .properties, entries: propertiesSchema.entries
            ))
        #expect(propertyHover.path == "gamemode")
        #expect(propertyHover.isValue)

        let tomlEntries = [SchemaEntry(path: "server.port", type: .int, doc: Fixtures.doc)]
        let tomlText = "[server]\nport = 25565"
        let tomlSource = tomlText as NSString
        let tomlKey = tomlSource.range(of: "port")
        let tomlHover = try #require(
            DocumentAnalyzer.hoverTarget(
                text: tomlText, offset: tomlKey.location + 1, format: .toml, entries: tomlEntries
            ))
        #expect(tomlHover.path == "server.port")
        #expect(!tomlHover.isValue)

        let jsonStore = try Fixtures.store()
        let jsonSchema = try #require(jsonStore.schema(forRelativePath: "ops.json", software: "paper", version: nil))
        let jsonText = "[{\"uuid\":\"abcd-1234\"}]"
        let jsonSource = jsonText as NSString
        let jsonValue = jsonSource.range(of: "abcd")
        let jsonHover = try #require(
            DocumentAnalyzer.hoverTarget(
                text: jsonText, offset: jsonValue.location + 2, format: .json, entries: jsonSchema.entries
            ))
        #expect(jsonHover.path == "[].uuid")
        #expect(jsonHover.isValue)
    }

    @Test func hoverTargetRejectsInvalidAndOutOfTokenOffsets() throws {
        let text = "enabled: true"
        let entries = [SchemaEntry(path: "enabled", type: .bool, doc: Fixtures.doc)]
        let source = text as NSString
        let keyRange = source.range(of: "enabled")
        #expect(DocumentAnalyzer.hoverTarget(text: text, offset: -1, format: .yaml, entries: entries) == nil)
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: text, offset: source.length, format: .yaml, entries: entries
            ) == nil)
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: text, offset: NSMaxRange(keyRange), format: .yaml, entries: entries
            ) == nil)
    }

    @Test func hoverTargetRejectsCommentsBlockScalarsAndEmptyTokens() throws {
        let entries = [
            SchemaEntry(path: "enabled", type: .bool, doc: Fixtures.doc),
            SchemaEntry(path: "description", type: .string, doc: Fixtures.doc),
        ]
        let comment = "# note\nenabled: true"
        let commentOffset = (comment as NSString).range(of: "note").location
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: comment, offset: commentOffset, format: .yaml, entries: entries
            ) == nil)

        let blockScalar = "description: |\n  hidden text"
        let blockOffset = (blockScalar as NSString).range(of: "hidden").location
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: blockScalar, offset: blockOffset, format: .yaml, entries: entries
            ) == nil)

        let emptyValue = "enabled:\nnext: true"
        let emptyValueOffset = (emptyValue as NSString).range(of: ":").location + 1
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: emptyValue, offset: emptyValueOffset, format: .yaml, entries: entries
            ) == nil)

        #expect(DocumentAnalyzer.hoverTarget(text: "{}", offset: 1, format: .json, entries: entries) == nil)
    }

    @Test func hoverTargetKeepsUnresolvedEntriesAndUnquotesKeys() throws {
        let unknown = "unknown: value"
        let unknownOffset = (unknown as NSString).range(of: "value").location
        let unresolved = try #require(
            DocumentAnalyzer.hoverTarget(text: unknown, offset: unknownOffset, format: .yaml, entries: []))
        #expect(unresolved.path == "unknown")
        #expect(unresolved.isValue)
        #expect(unresolved.entry == nil)

        let yamlText = "'display name': value"
        let yamlEntries = [SchemaEntry(path: "display name", type: .string, doc: Fixtures.doc)]
        let yamlOffset = (yamlText as NSString).range(of: "display").location
        let yamlTarget = try #require(
            DocumentAnalyzer.hoverTarget(
                text: yamlText, offset: yamlOffset, format: .yaml, entries: yamlEntries))
        #expect(yamlTarget.path == "display name")
        #expect(yamlTarget.entry?.path == "display name")

        let jsonText = "{\"display\\nname\": true}"
        let jsonEntries = [SchemaEntry(path: "display\nname", type: .bool, doc: Fixtures.doc)]
        let jsonOffset = (jsonText as NSString).range(of: "display").location
        let jsonTarget = try #require(
            DocumentAnalyzer.hoverTarget(
                text: jsonText, offset: jsonOffset, format: .json, entries: jsonEntries))
        #expect(jsonTarget.path == "display\nname")
        #expect(jsonTarget.entry?.path == "display\nname")
    }

    @Test func hoverTargetRejectsEmptyKeysAndRootJsonPaths() {
        let yamlEmptyKey = "'': value"
        #expect(
            DocumentAnalyzer.hoverTarget(
                text: yamlEmptyKey, offset: 1, format: .yaml, entries: []
            ) == nil)
        #expect(DocumentAnalyzer.hoverTarget(text: "true", offset: 1, format: .json, entries: []) == nil)
    }
}
