// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorEditorKit
import Testing

@testable import MCVector

@Suite("Files validation")
struct FilesValidateTests {
    @Test @MainActor func supportsOnlyTheValidationFileExtensions() {
        #expect(FilesModel.canValidate("server.yml"))
        #expect(FilesModel.canValidate("server.yaml"))
        #expect(FilesModel.canValidate("server.json"))
        #expect(FilesModel.canValidate("server.properties"))
        #expect(!FilesModel.canValidate("server.toml"))
        #expect(!FilesModel.canValidate("server.conf"))
    }

    @Test @MainActor func validYamlHasNoProblems() {
        let result = FilesModel.validateText(
            "motd: Hello\nmax-players: 20\n", fileName: "server.yml")
        #expect(isOK(result))
    }

    @Test @MainActor func malformedYamlReportsItsLine() {
        let result = FilesModel.validateText(
            "motd: Hello\nmax-players: 20\nplayers: [one, two\n", fileName: "server.yaml")

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Malformed YAML should report a syntax problem.")
            return
        }
        #expect(problems.count == 1)
        #expect(problems.first?.line == 3)
    }

    @Test @MainActor func overIndentedYamlReportsItsLine() {
        // tree-sitter makes the whole document the error here and points at line 1.
        let result = FilesModel.validateText(
            "settings:\n  enabled: true\n    broken: true\n", fileName: "config.yml")

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Over-indented YAML should report a syntax problem.")
            return
        }
        #expect(problems.first?.line == 3)
    }

    @Test func yamlIndentationFindsTabsAndChildrenOfValues() {
        #expect(FilesModel.yamlIndentationProblem(in: "a:\n\tb: 1\n") == 2)
        #expect(FilesModel.yamlIndentationProblem(in: "a: 1\n  b: 2\n") == 2)
        #expect(FilesModel.yamlIndentationProblem(in: "a:\n  b: 1\n  c:\n    - x\n    - y: 1\n      z: 2\n") == nil)
        #expect(FilesModel.yamlIndentationProblem(in: "# c\na: |\n  text\n") == nil)
    }

    @Test @MainActor func validJsonHasNoProblems() {
        let result = FilesModel.validateText(
            "{\"motd\": \"Hello\", \"maxPlayers\": 20}", fileName: "server.json")
        #expect(isOK(result))
    }

    @Test @MainActor func malformedJsonReportsItsLine() {
        let result = FilesModel.validateText(
            "{\n  \"motd\": \"Hello\",\n  \"players\": @\n}\n", fileName: "server.json")

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Malformed JSON should report a syntax problem.")
            return
        }
        #expect(problems.first?.line == 3)
    }

    @Test @MainActor func yamlSchemaProblemReportsItsLine() {
        let entry = schemaEntry(path: "max-players", type: .int, min: 1, max: 10)
        let result = FilesModel.validateText(
            "motd: Hello\nmax-players: no\n", fileName: "server.yml", entries: [entry])

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "An invalid YAML schema value should report a problem.")
            return
        }
        #expect(problems.count == 1)
        #expect(problems.first?.line == 2)
    }

    @Test @MainActor func propertiesSchemaProblemReportsItsLine() {
        let entry = schemaEntry(path: "max-players", type: .int, min: 1, max: 10)
        let result = FilesModel.validateText(
            "motd=Hello\nmax-players=11\n", fileName: "server.properties", entries: [entry])

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "An invalid Properties schema value should report a problem.")
            return
        }
        #expect(problems.count == 1)
        #expect(problems.first?.line == 2)
    }

    @Test @MainActor func unsupportedFormatIsNotReadOrParsed() {
        let result = FilesModel.validateText("anything", fileName: "server.toml")
        #expect(isUnsupported(result))
    }

    private func schemaEntry(
        path: String, type: ValueType, min: Double? = nil, max: Double? = nil
    ) -> SchemaEntry {
        SchemaEntry(
            path: path, type: type, min: min, max: max,
            doc: LocalizedText(en: "Test value.", ja: "テスト値。"))
    }

    @MainActor private func isOK(_ result: FilesValidation) -> Bool {
        if case .ok = result { return true }
        return false
    }

    @MainActor private func isUnsupported(_ result: FilesValidation) -> Bool {
        if case .unsupported = result { return true }
        return false
    }
}
