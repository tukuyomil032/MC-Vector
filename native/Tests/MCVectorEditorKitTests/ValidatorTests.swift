// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@Suite("Validator diagnostics")
struct ValidatorTests {

    @Test func validatorReportsTypeRangeEnumAndDuplicateProblems() throws {
        let schema = try Fixtures.paperSchema()
        let text = "settings:\n  enabled: maybe\n  max-players: 101\n  mode: impossible\n  mode: creative\n"
        let diagnostics = Validator.diagnostics(text: text, format: .yaml, entries: schema.entries)

        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.enabled" else { return false }
                if case .typeMismatch(expected: .bool) = diagnostic.kind { return true }
                return false
            })
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.max-players" else { return false }
                if case .outOfRange(min: let minimum, max: let maximum) = diagnostic.kind {
                    return minimum == 1 && maximum == 100
                }
                return false
            })
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.mode" else { return false }
                if case .notAllowed(let values) = diagnostic.kind {
                    return values == ["survival", "creative", "adventure", "spectator"]
                }
                return false
            })
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.mode" else { return false }
                if case .duplicateKey = diagnostic.kind { return true }
                return false
            })
        #expect(diagnostics.allSatisfy { $0.line >= 0 })

        #expect(Validator.diagnostics(text: "unowned: value\n", format: .yaml, entries: schema.entries).isEmpty)
    }

    @Test func validatorChecksQuotedTypesAndBoundsButSkipsStringAndCollections() {
        let entries = [
            SchemaEntry(path: "settings.enabled", type: .bool, doc: Fixtures.doc),
            SchemaEntry(path: "settings.port", type: .int, min: 1, max: 10, doc: Fixtures.doc),
            SchemaEntry(path: "settings.ratio", type: .float, min: 0, max: 1, doc: Fixtures.doc),
            SchemaEntry(path: "settings.mode", type: .enum, values: ["safe", "fast"], doc: Fixtures.doc),
            SchemaEntry(path: "settings.name", type: .string, doc: Fixtures.doc),
            SchemaEntry(path: "settings.items", type: .list, doc: Fixtures.doc),
            SchemaEntry(path: "settings.options", type: .map, doc: Fixtures.doc),
        ]
        let text = """
            [settings]
            enabled = "true"
            port = "5"
            ratio = -0.5
            mode = "unsafe"
            name = 7
            items = [true, 5]
            options = { anything = true }
            """
        let diagnostics = Validator.diagnostics(text: text, format: .toml, entries: entries)
        let mismatches = diagnostics.compactMap { diagnostic -> (String, ValueType)? in
            guard case .typeMismatch(let expected) = diagnostic.kind else { return nil }
            return (diagnostic.path, expected)
        }
        #expect(mismatches.contains { $0.0 == "settings.enabled" && $0.1 == .bool })
        #expect(mismatches.contains { $0.0 == "settings.port" && $0.1 == .int })
        #expect(!diagnostics.contains { $0.path == "settings.name" })
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.ratio" else { return false }
                if case .outOfRange(let minimum, let maximum) = diagnostic.kind { return minimum == 0 && maximum == 1 }
                return false
            })
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "settings.mode" else { return false }
                if case .notAllowed = diagnostic.kind { return true }
                return false
            })
        #expect(!diagnostics.contains { ["settings.items", "settings.options"].contains($0.path) })
    }

    @Test func validatorScopesJSONDuplicatesToTheirArrayElement() throws {
        let store = try Fixtures.store()
        let schema = try #require(store.schema(forRelativePath: "ops.json", software: "paper", version: nil))
        let text = """
            [
              {"uuid":"one","uuid":"two","level":"4"},
              {"uuid":"three","level":4}
            ]
            """
        let diagnostics = Validator.diagnostics(text: text, format: .json, entries: schema.entries)
        let duplicate = try #require(
            diagnostics.first { diagnostic in
                if case .duplicateKey = diagnostic.kind { return true }
                return false
            })
        #expect(duplicate.path == "[].uuid")
        #expect(duplicate.line == 1)
        #expect(
            diagnostics.filter { diagnostic in
                if case .duplicateKey = diagnostic.kind { return true }
                return false
            }.count == 1)
        #expect(
            diagnostics.contains { diagnostic in
                guard diagnostic.path == "[].level" else { return false }
                if case .typeMismatch(expected: .int) = diagnostic.kind { return true }
                return false
            })
    }

    @Test func emptyValuesDoNotProduceDiagnosticsInAnyFormat() {
        let propertiesEntries = [
            SchemaEntry(path: "enabled", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "mode", type: .enum, values: ["safe", "fast"], doc: edgeCaseDoc),
        ]
        #expect(
            Validator.diagnostics(
                text: "enabled=\nmode=", format: .properties, entries: propertiesEntries
            ).isEmpty)

        let yamlEntries = [
            SchemaEntry(path: "settings", type: .section, doc: edgeCaseDoc),
            SchemaEntry(path: "settings.enabled", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "settings.mode", type: .enum, values: ["safe", "fast"], doc: edgeCaseDoc),
        ]
        #expect(
            Validator.diagnostics(
                text: "settings:\n  enabled:\n  mode:", format: .yaml, entries: yamlEntries
            ).isEmpty)

        let tomlEntries = [
            SchemaEntry(path: "server.enabled", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "server.mode", type: .enum, values: ["safe", "fast"], doc: edgeCaseDoc),
        ]
        #expect(
            Validator.diagnostics(
                text: "[server]\nenabled = \nmode = ", format: .toml, entries: tomlEntries
            ).isEmpty)

        let jsonEntries = [
            SchemaEntry(path: "[].enabled", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "[].mode", type: .enum, values: ["safe", "fast"], doc: edgeCaseDoc),
        ]
        #expect(
            Validator.diagnostics(
                text: "[{\"enabled\": , \"mode\": }]", format: .json, entries: jsonEntries
            ).isEmpty)

        let numericEntries = [
            SchemaEntry(path: "port", type: .int, min: 1, max: 10, doc: edgeCaseDoc)
        ]
        #expect(Validator.diagnostics(text: "port=", format: .properties, entries: numericEntries).isEmpty)
        #expect(Validator.diagnostics(text: "port:", format: .yaml, entries: numericEntries).isEmpty)
        #expect(Validator.diagnostics(text: "port = ", format: .toml, entries: numericEntries).isEmpty)
        #expect(Validator.diagnostics(text: "{\"port\": }", format: .json, entries: numericEntries).isEmpty)
    }

    @Test func quotedEmptyValuesRemainInvalidForBoolAndIntegerEntries() {
        let entries = [
            SchemaEntry(path: "enabled", type: .bool, doc: edgeCaseDoc),
            SchemaEntry(path: "port", type: .int, min: 1, max: 10, doc: edgeCaseDoc),
        ]

        expectQuotedEmptyDiagnostics("enabled=\"\"\nport=\"\"", format: .properties, entries: entries)
        expectQuotedEmptyDiagnostics("enabled: \"\"\nport: \"\"", format: .yaml, entries: entries)
        expectQuotedEmptyDiagnostics("enabled = \"\"\nport = \"\"", format: .toml, entries: entries)
        expectQuotedEmptyDiagnostics("{\"enabled\": \"\", \"port\": \"\"}", format: .json, entries: entries)
    }
}

@Suite("Validator edge cases")
struct ValidatorBranchTests {

    @Test func validatorSkipsEmptySchemasAndUnknownPaths() {
        let boolEntry = SchemaEntry(path: "enabled", type: .bool, doc: Fixtures.doc)
        #expect(Validator.diagnostics(text: "enabled=maybe", format: .properties, entries: []).isEmpty)
        #expect(
            Validator.diagnostics(
                text: "unknown=maybe\nenabled=TRUE", format: .properties, entries: [boolEntry]
            ).isEmpty)
    }

    @Test func validatorAppliesFormatSpecificBooleanCaseRules() throws {
        let entry = SchemaEntry(path: "enabled", type: .bool, doc: Fixtures.doc)
        #expect(Validator.diagnostics(text: "enabled=TRUE", format: .properties, entries: [entry]).isEmpty)
        #expect(Validator.diagnostics(text: "enabled: FALSE", format: .yaml, entries: [entry]).isEmpty)
        #expect(Validator.diagnostics(text: "enabled = true", format: .toml, entries: [entry]).isEmpty)

        let tomlUppercase = try #require(
            Validator.diagnostics(text: "enabled = TRUE", format: .toml, entries: [entry]).first)
        #expect(tomlUppercase.kind == .typeMismatch(expected: .bool))

        let jsonEntries = [SchemaEntry(path: "[].enabled", type: .bool, doc: Fixtures.doc)]
        #expect(
            Validator.diagnostics(text: "[{\"enabled\": true}]", format: .json, entries: jsonEntries).isEmpty)
        let quotedJSON = try #require(
            Validator.diagnostics(text: "[{\"enabled\": \"true\"}]", format: .json, entries: jsonEntries).first)
        #expect(quotedJSON.kind == .typeMismatch(expected: .bool))
    }

    @Test func validatorSkipsEnumsWithoutValuesAndNonScalarSchemaTypes() {
        let entries = [
            SchemaEntry(path: "choice", type: .enum, doc: Fixtures.doc),
            SchemaEntry(path: "name", type: .string, doc: Fixtures.doc),
            SchemaEntry(path: "items", type: .list, doc: Fixtures.doc),
            SchemaEntry(path: "options", type: .map, doc: Fixtures.doc),
            SchemaEntry(path: "section", type: .section, doc: Fixtures.doc),
        ]
        let text = "choice=anything\nname=7\nitems=not-a-list\noptions=not-a-map\nsection=anything"
        #expect(Validator.diagnostics(text: text, format: .properties, entries: entries).isEmpty)
    }

    @Test func validatorAcceptsSignedNumbersAndInclusiveOptionalBounds() {
        let entries = [
            SchemaEntry(path: "signed", type: .int, min: -2, max: 2, doc: Fixtures.doc),
            SchemaEntry(path: "positive", type: .int, min: -2, max: 2, doc: Fixtures.doc),
            SchemaEntry(path: "ratio", type: .float, min: -1, max: 1, doc: Fixtures.doc),
            SchemaEntry(path: "minimum", type: .int, min: 0, doc: Fixtures.doc),
            SchemaEntry(path: "maximum", type: .float, max: 10, doc: Fixtures.doc),
            SchemaEntry(path: "unbounded", type: .int, doc: Fixtures.doc),
        ]
        let text = "signed=-2\npositive=+2\nratio=-1.0\nminimum=0\nmaximum=10.0\nunbounded=999"
        #expect(Validator.diagnostics(text: text, format: .properties, entries: entries).isEmpty)
    }

    @Test func validatorReportsViolationsAgainstSingleOptionalBounds() throws {
        let entries = [
            SchemaEntry(path: "minimum", type: .int, min: 0, doc: Fixtures.doc),
            SchemaEntry(path: "maximum", type: .float, max: 1, doc: Fixtures.doc),
        ]
        let diagnostics = Validator.diagnostics(
            text: "minimum=-1\nmaximum=1.5", format: .properties, entries: entries)
        let minimum = try #require(diagnostics.first { $0.path == "minimum" })
        let maximum = try #require(diagnostics.first { $0.path == "maximum" })
        #expect(minimum.kind == .outOfRange(min: 0, max: nil))
        #expect(maximum.kind == .outOfRange(min: nil, max: 1))
    }

    @Test func validatorRejectsMalformedAndNonFiniteNumbers() {
        let entries = [
            SchemaEntry(path: "integer", type: .int, doc: Fixtures.doc),
            SchemaEntry(path: "notANumber", type: .float, doc: Fixtures.doc),
            SchemaEntry(path: "overflow", type: .float, doc: Fixtures.doc),
        ]
        let diagnostics = Validator.diagnostics(
            text: "integer=2.0\nnotANumber=letters\noverflow=1e999", format: .properties, entries: entries)
        #expect(diagnostics.count == 3)
        #expect(diagnostics.contains { $0.path == "integer" && $0.kind == .typeMismatch(expected: .int) })
        #expect(diagnostics.contains { $0.path == "notANumber" && $0.kind == .typeMismatch(expected: .float) })
        #expect(diagnostics.contains { $0.path == "overflow" && $0.kind == .typeMismatch(expected: .float) })
    }

    @Test func validatorRequiresTomlUnderscoresBetweenNumericDigits() {
        let names = ["valid", "float", "leading", "trailing", "doubled", "hexLetter"]
        let entries =
            names.map { SchemaEntry(path: $0, type: .int, doc: Fixtures.doc) }
            + [SchemaEntry(path: "decimal", type: .float, doc: Fixtures.doc)]
        let text =
            "valid=1_000\nfloat=1_000\nleading=_1000\ntrailing=1000_\ndoubled=1__000\nhexLetter=1_A\ndecimal=1_000.5"
        let diagnostics = Validator.diagnostics(text: text, format: .toml, entries: entries)
        #expect(diagnostics.count == 4)
        #expect(Set(diagnostics.map(\.path)) == ["leading", "trailing", "doubled", "hexLetter"])
        #expect(diagnostics.allSatisfy { $0.kind == .typeMismatch(expected: .int) })
    }

    @Test func validatorReportsDuplicateAndValueIssuesWithExactRangesAndIds() throws {
        let text = "enabled=maybe\nenabled=no"
        let entries = [SchemaEntry(path: "enabled", type: .bool, doc: Fixtures.doc)]
        let diagnostics = Validator.diagnostics(text: text, format: .properties, entries: entries)
        #expect(diagnostics.count == 3)

        let source = text as NSString
        let duplicateKeyRange = source.range(of: "enabled", options: .backwards)
        let secondValueRange = source.range(of: "no", options: .backwards)
        let duplicate = try #require(diagnostics.first { $0.kind == .duplicateKey })
        #expect(duplicate.range == duplicateKeyRange)
        #expect(duplicate.line == 1)
        #expect(duplicate.id == "enabled:\(duplicateKeyRange.location):\(duplicateKeyRange.length):duplicate")

        let secondMismatch = try #require(diagnostics.last { $0.kind == .typeMismatch(expected: .bool) })
        #expect(secondMismatch.range == secondValueRange)
        #expect(secondMismatch.line == 1)
        #expect(secondMismatch.id == "enabled:\(secondValueRange.location):\(secondValueRange.length):type")
    }

    @Test func validatorUsesDistinctIdsForRangeAndEnumDiagnostics() throws {
        let entries = [
            SchemaEntry(path: "port", type: .int, min: 1, max: 10, doc: Fixtures.doc),
            SchemaEntry(path: "mode", type: .enum, values: ["safe", "fast"], doc: Fixtures.doc),
        ]
        let diagnostics = Validator.diagnostics(
            text: "port=11\nmode=unknown", format: .properties, entries: entries)
        let range = try #require(diagnostics.first { $0.path == "port" })
        let enumeration = try #require(diagnostics.first { $0.path == "mode" })
        #expect(range.id.hasSuffix(":range"))
        #expect(enumeration.id.hasSuffix(":enum"))
    }
}
