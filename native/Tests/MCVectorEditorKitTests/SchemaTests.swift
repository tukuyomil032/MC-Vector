// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@Suite("Editor schema model and store")
struct SchemaTests {
    @Test func minecraftVersionsCompareNumericComponents() throws {
        let patch4 = try #require(MinecraftVersion("1.21.4"))
        let patch10 = try #require(MinecraftVersion("1.21.10"))
        let nextMajor = try #require(MinecraftVersion("26.1"))
        let compact = try #require(MinecraftVersion("1.21"))
        let explicitZero = try #require(MinecraftVersion("1.21.0"))

        #expect(patch4 < patch10)
        #expect(patch10 < nextMajor)
        #expect(compact == explicitZero)
        #expect(MinecraftVersion("1.x") == nil)
        #expect(MinecraftVersion("1..2") == nil)
    }

    @Test func schemaStoreFiltersVersionSoftwareAndExactPaths() throws {
        let store = try Fixtures.store()

        let oldest = store.schema(forRelativePath: "config/paper-global.yml", software: "Paper", version: "1.20")
        let latest = store.schema(forRelativePath: "config/paper-global.yml", software: "LeafMC", version: "1.21.4")
        #expect(oldest?.id == "paper-global")
        #expect(latest?.id == "paper-global")
        #expect(store.schema(forRelativePath: "config/paper-global.yml", software: "Paper", version: "1.19.4") == nil)
        #expect(store.schema(forRelativePath: "config/paper-global.yml", software: "Paper", version: "1.21.5") == nil)
        #expect(
            store.schema(forRelativePath: "config/paper-global.yml.bak", software: "Paper", version: "1.21.4") == nil)
        #expect(store.schema(forRelativePath: "config/paper-global.yml", software: "Spigot", version: "1.21.4") == nil)

        let schema = try #require(latest)
        let entriesAtBoundary = store.entries(of: schema, version: "1.21.4").map(\.path)
        #expect(entriesAtBoundary.contains("settings.retired"))
        #expect(entriesAtBoundary.contains("settings.modern"))
        #expect(!store.entries(of: schema, version: "1.21.3").contains { $0.path == "settings.modern" })
    }

    @Test func serverSoftwareMapsOnlyTheKnownServerAliases() {
        #expect(ServerSoftware.id(for: "Purpur") == "paper")
        #expect(ServerSoftware.id(for: "NeoForge") == "forge")
        #expect(ServerSoftware.id(for: "CraftBukkit") == "spigot")
        #expect(ServerSoftware.id(for: "LeafMC") == "leaf")
        #expect(ServerSoftware.id(for: "Velocity") == "velocity")
        #expect(ServerSoftware.id(for: "Waterfall") == "waterfall")
        #expect(ServerSoftware.id(for: "BungeeCord") == "bungeecord")
    }

    @Test func minecraftVersionParsingRejectsEmptyUnicodeAndOverflowComponents() {
        #expect(MinecraftVersion("") == nil)
        #expect(MinecraftVersion(".") == nil)
        #expect(MinecraftVersion("1.") == nil)
        #expect(MinecraftVersion(" 1.2") == nil)
        #expect(MinecraftVersion("١.٢") == nil)
        #expect(MinecraftVersion("999999999999999999999999999999999999") == nil)
        #expect(MinecraftVersion("01.002") == MinecraftVersion("1.2"))
    }

    @Test func minecraftVersionComparisonPadsMissingComponentsWithZero() throws {
        let short = try #require(MinecraftVersion("1.2.3"))
        let padded = try #require(MinecraftVersion("1.2.3.0.0"))
        let greater = try #require(MinecraftVersion("1.2.3.1"))

        #expect(short == padded)
        #expect(!(short < padded))
        #expect(!(padded < short))
        #expect(short < greater)
    }

    @Test func jsonValueDecodesAndEncodesEveryJSONShape() throws {
        let jsonValues: [(String, JSONValue)] = [
            ("null", .null),
            ("true", .bool(true)),
            ("14.5", .number(14.5)),
            ("\"hello\"", .string("hello")),
            ("[1,false]", .array([.number(1), .bool(false)])),
            ("{\"answer\":42}", .object(["answer": .number(42)])),
        ]

        for (json, expected) in jsonValues {
            let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
            #expect(decoded == expected)

            let encoded = try JSONEncoder().encode(expected)
            #expect(try JSONDecoder().decode(JSONValue.self, from: encoded) == expected)
        }
    }

    @Test func jsonValueDisplayTextFormatsScalarsAndSortedContainers() {
        #expect(JSONValue.string("hello").displayText == "hello")
        #expect(JSONValue.number(42.0).displayText == "42")
        #expect(JSONValue.number(1.25).displayText == "1.25")
        #expect(JSONValue.number(.infinity).displayText == String(Double.infinity))
        #expect(JSONValue.bool(false).displayText == "false")
        #expect(JSONValue.null.displayText == "null")
        #expect(JSONValue.array([.number(1), .null]).displayText == "[1,null]")
        #expect(
            JSONValue.object(["z": .string("https://example.invalid"), "a": .bool(true)]).displayText
                == "{\"a\":true,\"z\":\"https://example.invalid\"}")
        #expect(JSONValue.object(["bad": .number(.nan)]).displayText == "null")
    }

    @Test func localizedTextUsesJapaneseOnlyForTheJapaneseLanguageCode() {
        let text = LocalizedText(en: "English", ja: "日本語")
        #expect(text.text(language: "ja") == "日本語")
        #expect(text.text(language: "en") == "English")
        #expect(text.text(language: "JA") == "English")
    }

    @Test func schemaStoreLoadsRegularJSONFilesAndIgnoresOtherEntries() throws {
        let directory = try makeSchemaTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }

        let schema = ConfigSchema(
            id: "loaded", title: "Loaded schema", format: .yaml,
            files: ["config/example.yml"], software: ["paper"],
            sources: [], entries: [])
        let encoded = try JSONEncoder().encode(schema)
        try encoded.write(to: directory.appendingPathComponent("valid.JSON"))
        try Data("ignored".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("folder.json", isDirectory: true),
            withIntermediateDirectories: false)

        let store = try SchemaStore(directory: directory)
        #expect(
            store.schema(forRelativePath: "config/example.yml", software: "PAPER", version: nil)?.id == "loaded")
        #expect(store.schema(forRelativePath: "notes.txt", software: "paper", version: nil) == nil)
    }

    @Test func schemaStoreAcceptsEmptyDirectoriesAndRejectsMalformedJSON() throws {
        let emptyDirectory = try makeSchemaTestDirectory()
        defer { try? FileManager.default.removeItem(at: emptyDirectory) }
        let emptyStore = try SchemaStore(directory: emptyDirectory)
        #expect(emptyStore.schema(forRelativePath: "missing.yml", software: "paper", version: nil) == nil)

        let malformedDirectory = try makeSchemaTestDirectory()
        defer { try? FileManager.default.removeItem(at: malformedDirectory) }
        try Data("{".utf8).write(to: malformedDirectory.appendingPathComponent("broken.json"))
        #expect(throws: (any Error).self) {
            _ = try SchemaStore(directory: malformedDirectory)
        }
    }

    @Test func schemaStoreTreatsUnparseableVersionsAndBoundsAsUnbounded() throws {
        let store = try Fixtures.store()
        let schema = try #require(
            store.schema(forRelativePath: "config/paper-global.yml", software: "paper", version: nil))
        #expect(
            store.schema(
                forRelativePath: "config/paper-global.yml", software: "paper", version: "not-a-version"
            )?.id == schema.id)
        #expect(store.entries(of: schema, version: "not-a-version") == store.entries(of: schema, version: nil))

        let directory = try makeSchemaTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let badBounds = ConfigSchema(
            id: "bad-bounds", title: "Invalid bounds", format: .yaml,
            files: ["invalid.yml"], software: ["paper"], since: "after", until: "before",
            sources: [],
            entries: [
                SchemaEntry(path: "value", type: .string, since: "later", until: "earlier", doc: Fixtures.doc)
            ])
        try JSONEncoder().encode(badBounds).write(to: directory.appendingPathComponent("bad-bounds.json"))

        let badBoundStore = try SchemaStore(directory: directory)
        let selected = try #require(
            badBoundStore.schema(forRelativePath: "invalid.yml", software: "paper", version: "1.20"))
        #expect(badBoundStore.entries(of: selected, version: "1.20").map(\.path) == ["value"])
    }
}

private func makeSchemaTestDirectory() throws -> URL {
    let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let directory = packageRoot.appendingPathComponent(
        ".build/t1-b-schema-tests/\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}
