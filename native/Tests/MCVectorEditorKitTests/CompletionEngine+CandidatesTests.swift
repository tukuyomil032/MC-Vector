// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorEditorKit

@Suite("Editor completion candidates")
struct CompletionEngineCandidatesTests {
    @Test func rankCandidatesKeepsStableTiesAndDefaultPriority() {
        let tieCandidates = [
            makeCandidate("alpha"),
            makeCandidate("atom"),
        ]
        let tied = CompletionEngine.rankCandidates(
            tieCandidates, prefix: "a", preserveUnmatchedValues: false)

        let defaults = CompletionEngine.rankCandidates(
            [makeCandidate("first", score: 0.1), makeCandidate("preferred", score: 0.8)],
            prefix: "", preserveUnmatchedValues: false)

        #expect(tied.map(\.label) == ["alpha", "atom"])
        #expect(defaults.map(\.label) == ["preferred", "first"])
    }

    @Test func rankCandidatesKeepsUnmatchedValuesInSchemaOrder() {
        let entry = SchemaEntry(
            path: "mode", type: .enum, values: ["fast", "medium", "slow"], doc: edgeCaseDoc)
        let candidates = [
            makeCandidate("slow", entry: entry),
            makeCandidate("other", entry: entry),
            makeCandidate("fast", entry: entry),
            makeCandidate("medium", entry: entry),
        ]

        let ranked = CompletionEngine.rankCandidates(
            candidates, prefix: "zzz", preserveUnmatchedValues: true)

        #expect(ranked.map(\.label) == ["fast", "medium", "slow", "other"])
        #expect(ranked.allSatisfy { $0.matchedRanges.isEmpty })
    }

    @Test func keyCandidatesDeduplicateSectionsFilterHeadersAndMatchWildcards() {
        let entries = [
            SchemaEntry(path: "root.section", type: .section, doc: edgeCaseDoc),
            SchemaEntry(path: "root.section.child", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "root.*.difficulty", type: .string, doc: edgeCaseDoc),
            SchemaEntry(path: "root.*.mode", type: .enum, doc: edgeCaseDoc),
        ]
        let rootContext = cursorContext(path: ["root"])
        let rootCandidates = CompletionEngine.keyCandidates(
            text: "", cursor: 0, format: .yaml, context: rootContext, entries: entries)
        let section = rootCandidates.first { $0.label == "section" }

        let wildcardCandidates = CompletionEngine.keyCandidates(
            text: "", cursor: 0, format: .yaml,
            context: cursorContext(path: ["root", "survival"]), entries: entries)

        let headerEntries = [
            SchemaEntry(path: "server", type: .section, doc: edgeCaseDoc),
            SchemaEntry(path: "server.port", type: .int, doc: edgeCaseDoc),
            SchemaEntry(path: "motd", type: .string, doc: edgeCaseDoc),
        ]
        let headerCandidates = CompletionEngine.keyCandidates(
            text: "", cursor: 0, format: .toml,
            context: cursorContext(isHeader: true), entries: headerEntries)

        #expect(rootCandidates.filter { $0.label == "section" }.count == 1)
        #expect(section?.kind == .section)
        #expect(wildcardCandidates.map(\.label) == ["difficulty", "mode"])
        #expect(headerCandidates.map(\.label) == ["server"])
        #expect(headerCandidates.first?.insertText == "server")
    }

    @Test func keyCandidatesUseFormatSpecificInsertions() {
        let samples = [
            KeyInsertionCase(format: .properties, path: "server-port", parent: [], insertion: "server-port="),
            KeyInsertionCase(format: .yaml, path: "enabled", parent: [], insertion: "enabled: "),
            KeyInsertionCase(format: .toml, path: "server.port", parent: ["server"], insertion: "port = "),
            KeyInsertionCase(format: .json, path: "[].name", parent: ["[]"], insertion: "\"name\": "),
        ]

        for sample in samples {
            let entry = SchemaEntry(path: sample.path, type: .bool, doc: edgeCaseDoc)
            let candidates = CompletionEngine.keyCandidates(
                text: "", cursor: 0, format: sample.format,
                context: cursorContext(path: sample.parent), entries: [entry])

            #expect(candidates.first?.insertText == sample.insertion)
        }
    }

    @Test func valueCandidatesSkipNullAndJSONNumericDefaultsAndDeduplicateValues() {
        let nullDefault = SchemaEntry(
            path: "mode", type: .enum, default: .null, values: ["survival"], doc: edgeCaseDoc)
        let nullSuggestions = CompletionEngine.valueCandidates(
            text: "", format: .yaml, context: cursorContext(path: ["mode"], isValue: true),
            entries: [nullDefault])

        let numericDefault = SchemaEntry(
            path: "port", type: .int, default: .number(25565), doc: edgeCaseDoc)
        let numericJSONSuggestions = CompletionEngine.valueCandidates(
            text: "", format: .json, context: cursorContext(path: ["port"], isValue: true),
            entries: [numericDefault])

        let enumDefault = SchemaEntry(
            path: "mode", type: .enum, default: .string("survival"),
            values: ["survival", "creative", "creative"], doc: edgeCaseDoc)
        let enumSuggestions = CompletionEngine.valueCandidates(
            text: "", format: .yaml, context: cursorContext(path: ["mode"], isValue: true),
            entries: [enumDefault])

        #expect(nullSuggestions.map(\.label) == ["survival"])
        #expect(numericJSONSuggestions.isEmpty)
        #expect(enumSuggestions.map(\.label) == ["survival", "creative"])
        #expect(enumSuggestions.first?.score == 0.5)
        #expect(enumSuggestions.map(\.insertText) == ["survival", "creative"])
    }

    @Test func completionOnFiveMiBYAMLStaysBelowFiftyMillisecondsAfterWarmup() throws {
        let schema = try Fixtures.paperSchema()
        let text = String(repeating: "x: y\n", count: 1_048_576)
        let cursor = (text as NSString).length

        _ = CompletionEngine.complete(
            text: text, cursor: cursor, format: .yaml, schema: schema, entries: schema.entries)
        // The time this thread computes, not the time that passes: the whole suite runs in
        // parallel, and on a busy CI Mac every run waits for the CPU (52-94 ms that way, about
        // 20 ms otherwise). The fastest of five, as the CPU's own speed varies too.
        let runs = (0..<5).map { _ in
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            _ = CompletionEngine.complete(
                text: text, cursor: cursor, format: .yaml, schema: schema, entries: schema.entries)
            return Duration.nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
        }
        let elapsed = runs.min() ?? .zero
        print("5 MiB YAML completion elapsed: \(elapsed) (runs: \(runs))")
        #expect(elapsed < .milliseconds(50))
    }

    @Test func boolAndEnumPrefixesHighlightMatchesAndKeepOtherValuesInSchemaOrder() throws {
        let valueNames = ["survival", "creative", "adventure", "spectator"]
        let stringValues = ["peaceful", "normal", "hard"]
        let cases: [PrefixFormatCase] = [
            PrefixFormatCase(
                format: .properties, boolPath: "online-mode", enumPath: "gamemode", stringPath: "difficulty",
                boolText: "online-mode=t", enumText: "gamemode=crea", stringText: "difficulty=n",
                boolNoMatchText: "online-mode=zzz", enumNoMatchText: "gamemode=zzz"),
            PrefixFormatCase(
                format: .yaml, boolPath: "online-mode", enumPath: "gamemode", stringPath: "difficulty",
                boolText: "online-mode: t", enumText: "gamemode: crea", stringText: "difficulty: n",
                boolNoMatchText: "online-mode: zzz", enumNoMatchText: "gamemode: zzz"),
            PrefixFormatCase(
                format: .toml, boolPath: "server.online-mode", enumPath: "server.gamemode",
                stringPath: "server.difficulty", boolText: "[server]\nonline-mode = t",
                enumText: "[server]\ngamemode = crea", stringText: "[server]\ndifficulty = n",
                boolNoMatchText: "[server]\nonline-mode = zzz", enumNoMatchText: "[server]\ngamemode = zzz"),
            PrefixFormatCase(
                format: .json, boolPath: "[].online-mode", enumPath: "[].gamemode", stringPath: "[].difficulty",
                boolText: "[{\"online-mode\": t}]", enumText: "[{\"gamemode\": crea}]",
                stringText: "[{\"difficulty\": n}]", boolNoMatchText: "[{\"online-mode\": zzz}]",
                enumNoMatchText: "[{\"gamemode\": zzz}]"),
        ]

        for item in cases {
            let schema = edgeCaseSchema(
                format: item.format,
                entries: [
                    SchemaEntry(path: item.boolPath, type: .bool, doc: edgeCaseDoc),
                    SchemaEntry(
                        path: item.enumPath, type: .enum, default: .string("spectator"),
                        values: valueNames, doc: edgeCaseDoc),
                    SchemaEntry(path: item.stringPath, type: .string, values: stringValues, doc: edgeCaseDoc),
                ])

            let boolResult = try #require(edgeCaseCompletion(item.boolText, format: item.format, schema: schema))
            #expect(boolResult.candidates.map(\.label) == ["true", "false"])
            #expect(boolResult.candidates[0].matchedRanges == [0..<1])
            #expect(boolResult.candidates[1].matchedRanges.isEmpty)

            let enumResult = try #require(edgeCaseCompletion(item.enumText, format: item.format, schema: schema))
            #expect(enumResult.candidates.map(\.label) == ["creative", "survival", "adventure", "spectator"])
            #expect(enumResult.candidates[0].matchedRanges == [0..<4])
            let unmatchedEnumLabels = enumResult.candidates.dropFirst().map(\.label)
            #expect(unmatchedEnumLabels == ["survival", "adventure", "spectator"])
            #expect(enumResult.candidates.dropFirst().allSatisfy { $0.matchedRanges.isEmpty })

            let stringResult = try #require(edgeCaseCompletion(item.stringText, format: item.format, schema: schema))
            #expect(stringResult.candidates.map(\.label) == ["normal", "peaceful", "hard"])
            #expect(stringResult.candidates[0].matchedRanges == [0..<1])
            #expect(stringResult.candidates.dropFirst().allSatisfy { $0.matchedRanges.isEmpty })

            try expectNoMatchValues(
                item.boolNoMatchText, format: item.format, schema: schema, expectedLabels: ["true", "false"])
            try expectNoMatchValues(
                item.enumNoMatchText, format: item.format, schema: schema,
                expectedLabels: ["survival", "creative", "adventure", "spectator"])
        }
    }

    @Test func emptyValueCompletionKeepsCaretRangeAndEmptyPrefixAcrossFormats() throws {
        let properties = edgeCaseSchema(
            format: .properties, entries: [SchemaEntry(path: "enabled", type: .bool, doc: edgeCaseDoc)])
        let yaml = edgeCaseSchema(
            format: .yaml, entries: [SchemaEntry(path: "enabled", type: .bool, doc: edgeCaseDoc)])
        let toml = edgeCaseSchema(
            format: .toml, entries: [SchemaEntry(path: "server.enabled", type: .bool, doc: edgeCaseDoc)])
        let jsonSchema = edgeCaseSchema(
            format: .json, entries: [SchemaEntry(path: "[].enabled", type: .bool, doc: edgeCaseDoc)])

        try expectEmptyValueCompletion("enabled=", format: .properties, schema: properties)
        try expectEmptyValueCompletion("enabled:", format: .yaml, schema: yaml)
        try expectEmptyValueCompletion("enabled: ", format: .yaml, schema: yaml)
        try expectEmptyValueCompletion("[server]\nenabled = ", format: .toml, schema: toml)

        let spacedProperties = "enabled=   "
        try expectEmptyValueCompletion(
            spacedProperties, format: .properties, schema: properties,
            cursor: (spacedProperties as NSString).range(of: "=").location + 1)
        let spacedYAML = "enabled:   "
        try expectEmptyValueCompletion(
            spacedYAML, format: .yaml, schema: yaml,
            cursor: (spacedYAML as NSString).range(of: ":").location + 1)
        let spacedTOML = "[server]\nenabled =   "
        try expectEmptyValueCompletion(
            spacedTOML, format: .toml, schema: toml,
            cursor: (spacedTOML as NSString).range(of: "=").location + 2)
        let spacedJSON = "[{\"enabled\":   }]"
        try expectEmptyValueCompletion(
            spacedJSON, format: .json, schema: jsonSchema,
            cursor: (spacedJSON as NSString).range(of: ":").location + 2)
        let emptyJSON = "[{\"enabled\": }]"
        try expectEmptyValueCompletion(
            emptyJSON, format: .json, schema: jsonSchema,
            cursor: (emptyJSON as NSString).range(of: "}").location)
    }
}

private func makeCandidate(
    _ label: String, score: Double = 0, entry: SchemaEntry? = nil
) -> CompletionCandidate {
    CompletionCandidate(id: label, label: label, insertText: label, kind: .value, entry: entry, score: score)
}

private func cursorContext(
    path: [String] = [], isValue: Bool = false, isHeader: Bool = false
) -> EditorCursorContext {
    EditorCursorContext(
        path: path, range: NSRange(location: 0, length: 0), isValue: isValue,
        prefix: "", rawValue: nil, siblings: [], isHeader: isHeader,
        isBlockScalar: false, line: 0)
}

private struct KeyInsertionCase {
    let format: ConfigFormat
    let path: String
    let parent: [String]
    let insertion: String
}
