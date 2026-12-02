// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("TOML cursor and occurrence parsing")
struct DocumentContextTOMLTests {
    @Test func tomlCompletionUnderstandsTableHeadersAndKeys() throws {
        let entry = SchemaEntry(path: "server.port", type: .int, doc: Fixtures.doc)
        let schema = Fixtures.schema(
            format: .toml,
            entries: [
                SchemaEntry(path: "server", type: .section, doc: Fixtures.doc), entry,
                SchemaEntry(path: "logging.level", type: .string, doc: Fixtures.doc),
            ])

        let header = CompletionEngine.complete(
            text: "[serv", cursor: 5, format: .toml, schema: schema, entries: schema.entries
        )
        #expect(header?.candidates.contains { $0.label.contains("server") } == true)

        let keyText = "[server]\npo"
        let key = CompletionEngine.complete(
            text: keyText, cursor: (keyText as NSString).length,
            format: .toml, schema: schema, entries: schema.entries
        )
        #expect(key?.candidates.contains { $0.label == "port" } == true)
        #expect(key?.candidates.contains { $0.label == "level" } == false)
        let keyResult = try #require(key)
        let port = try #require(keyResult.candidates.first { $0.entry?.path == "server.port" })
        #expect(applying(port, from: keyResult, to: keyText) == "[server]\nport = ")

        let existingAssignment = "[server]\npo=25565"
        let assignmentResult = try #require(
            CompletionEngine.complete(
                text: existingAssignment,
                cursor: (existingAssignment as NSString).range(of: "po=").location + 2,
                format: .toml, schema: schema, entries: schema.entries
            ))
        let assignmentPort = try #require(assignmentResult.candidates.first { $0.entry?.path == "server.port" })
        #expect(applying(assignmentPort, from: assignmentResult, to: existingAssignment) == "[server]\nport = 25565")

        let valueText = "[server]\nenabled = "
        let valueSchema = Fixtures.schema(
            format: .toml,
            entries: [
                SchemaEntry(path: "server.enabled", type: .bool, default: .bool(true), doc: Fixtures.doc),
                SchemaEntry(
                    path: "server.mode", type: .enum, default: .string("survival"), values: ["survival", "creative"],
                    doc: Fixtures.doc),
            ])
        let boolValue = try #require(
            CompletionEngine.complete(
                text: valueText, cursor: (valueText as NSString).length,
                format: .toml, schema: valueSchema, entries: valueSchema.entries
            ))
        #expect(boolValue.candidates.prefix(2).map(\.label) == ["true", "false"])

        let modeText = "[server]\nmode = \"\""
        let modeCursor = (modeText as NSString).length - 1
        let modeValue = try #require(
            CompletionEngine.complete(
                text: modeText, cursor: modeCursor,
                format: .toml, schema: valueSchema, entries: valueSchema.entries
            ))
        let survival = try #require(modeValue.candidates.first { $0.label == "survival" })
        #expect(applying(survival, from: modeValue, to: modeText) == "[server]\nmode = \"survival\"")
    }

    @Test func tomlHelpersSplitQuotedDottedPathsAndTrackArrayTables() {
        #expect(DocumentContext.dottedParts("server.\"display.name\".port") == ["server", "display.name", "port"])
        #expect(DocumentContext.dottedParts("server.'display.name'.port") == ["server", "display.name", "port"])
        #expect(DocumentContext.dottedParts("server.\"escaped\\\"name\".port") == ["server", "escaped\"name", "port"])

        let source = "[server]\nport = 25565\n[[plugins.core]]\nname = \"Core\"" as NSString
        let currentTable = DocumentContext.currentTOMLTable(source, before: source.range(of: "name").location)
        #expect(currentTable == ["plugins", "core", "[]"])

        let token = "server.\"display.name\"" as NSString
        let tokenRange = NSRange(location: 0, length: token.length)
        let lastSegment = DocumentContext.tomlLastSegmentRange(token, tokenRange)
        #expect(DocumentContext.string(token, lastSegment) == "\"display.name\"")
    }
}
