// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorEditorKit
import Testing

@testable import MCVector

@Suite("Files actions validation")
struct FilesActionsValidateTests {
    @Test @MainActor func supportsOnlyTheValidationFileExtensions() {
        #expect(FilesHost.canValidate("server.yml"))
        #expect(FilesHost.canValidate("server.yaml"))
        #expect(FilesHost.canValidate("server.json"))
        #expect(FilesHost.canValidate("server.properties"))
        #expect(!FilesHost.canValidate("server.toml"))
        #expect(!FilesHost.canValidate("server.conf"))
        #expect(FilesHost.canValidate("SERVER.YAML"))
        #expect(FilesHost.canValidate("server.JSON"))
        #expect(FilesHost.canValidate("server.PROPERTIES"))
        #expect(!FilesHost.canValidate(".yaml"))
        #expect(!FilesHost.canValidate("server."))
    }

    @Test @MainActor func validYamlHasNoProblems() {
        let result = FilesHost.validateText(
            "motd: Hello\nmax-players: 20\n", fileName: "server.yml")
        #expect(isOK(result))
    }

    @Test @MainActor func malformedYamlReportsItsLine() {
        let result = FilesHost.validateText(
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
        let result = FilesHost.validateText(
            "settings:\n  enabled: true\n    broken: true\n", fileName: "config.yml")

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Over-indented YAML should report a syntax problem.")
            return
        }
        #expect(problems.first?.line == 3)
    }

    @Test func yamlIndentationFindsTabsAndChildrenOfValues() {
        #expect(FilesHost.yamlIndentationProblem(in: "a:\n\tb: 1\n") == 2)
        #expect(FilesHost.yamlIndentationProblem(in: "a: 1\n  b: 2\n") == 2)
        #expect(FilesHost.yamlIndentationProblem(in: "a:\n  b: 1\n  c:\n    - x\n    - y: 1\n      z: 2\n") == nil)
        #expect(FilesHost.yamlIndentationProblem(in: "# c\na: |\n  text\n") == nil)
        #expect(FilesHost.yamlIndentationProblem(in: "\r\na:\r\n  b: 1\r\n") == nil)
        #expect(FilesHost.yamlIndentationProblem(in: "a:\n\n  # child comment\n  b: 1\n") == nil)
    }

    /// Used to flag "|-" and ">-" values: only a bare "|" or ">" opened a block.
    @Test func yamlBlockScalarsWithChompingIndicatorsAllowIndentedContent() {
        #expect(FilesHost.yamlIndentationProblem(in: "motd: |-\n  first line\n  second line\n") == nil)
        #expect(FilesHost.yamlIndentationProblem(in: "motd: >- # folded\n  first line\n") == nil)
        #expect(FilesHost.yamlIndentationProblem(in: "motd: |+2\n    kept\n") == nil)
    }

    @Test(arguments: ["|", ">", "|-", ">+", "|2", "|-2", ">2+", "key: |", "key: >-"])
    func blockScalarHeadersAreRecognised(line: String) {
        #expect(FilesHost.isBlockScalarHeader(line))
    }

    @Test(arguments: ["key: value", "key: |text", "key: ||", "key: |--", "key: >0", "key: -", "key: a|"])
    func otherValuesAreNotBlockScalars(line: String) {
        #expect(!FilesHost.isBlockScalarHeader(line))
    }

    @Test func aValueAfterAPlainScalarStillFlagsDeeperIndentation() {
        #expect(FilesHost.yamlIndentationProblem(in: "motd: hello\n  stray: 1\n") == 2)
    }

    @Test @MainActor func validJsonHasNoProblems() {
        let result = FilesHost.validateText(
            "{\"motd\": \"Hello\", \"maxPlayers\": 20}", fileName: "server.json")
        #expect(isOK(result))
    }

    @Test @MainActor func malformedJsonReportsItsLine() {
        let result = FilesHost.validateText(
            "{\n  \"motd\": \"Hello\",\n  \"players\": @\n}\n", fileName: "server.json")

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Malformed JSON should report a syntax problem.")
            return
        }
        #expect(problems.first?.line == 3)
    }

    @Test @MainActor func yamlSchemaProblemReportsItsLine() {
        let entry = schemaEntry(path: "max-players", type: .int, min: 1, max: 10)
        let result = FilesHost.validateText(
            "motd: Hello\nmax-players: no\n", fileName: "server.yml", entries: [entry])

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "An invalid YAML schema value should report a problem.")
            return
        }
        #expect(problems.count == 1)
        #expect(problems.first?.line == 2)
    }

    @Test @MainActor func yamlSchemaReportsRangeAndAllowedValueViolations() {
        let entries = [
            schemaEntry(path: "max-players", type: .int, min: 1, max: 10),
            schemaEntry(path: "mode", type: .enum, values: ["survival", "creative"]),
        ]

        let result = FilesHost.validateText(
            "max-players: 11\nmode: adventure\n", fileName: "server.yml", entries: entries)

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "Out-of-range and disallowed values should be reported.")
            return
        }
        #expect(problems.map(\.line) == [1, 2])
        #expect(problems.allSatisfy { !$0.message.isEmpty })
    }

    @Test @MainActor func propertiesSchemaProblemReportsItsLine() {
        let entry = schemaEntry(path: "max-players", type: .int, min: 1, max: 10)
        let result = FilesHost.validateText(
            "motd=Hello\nmax-players=11\n", fileName: "server.properties", entries: [entry])

        guard case .problems(let problems) = result else {
            #expect(Bool(false), "An invalid Properties schema value should report a problem.")
            return
        }
        #expect(problems.count == 1)
        #expect(problems.first?.line == 2)
    }

    @Test @MainActor func unsupportedFormatIsNotReadOrParsed() {
        let result = FilesHost.validateText("anything", fileName: "server.toml")
        #expect(isUnsupported(result))
    }

    @Test @MainActor func validateReadsARealWorkspaceFileThroughTheCore() async throws {
        let workspace = try TestCore.workspace("validate-read")
        try TestDirectory.write("motd: Hello\nmax-players: 20\n", to: "server.yml", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        host.model.navigate(to: [workspace.relative])

        let result = await host.validate("server.yml")

        #expect(isOK(result))
    }

    @Test @MainActor func validateReportsSyntaxAndReadErrorsFromTheCore() async throws {
        let workspace = try TestCore.workspace("validate-errors")
        try TestDirectory.write("players: [one, two\n", to: "broken.yaml", in: workspace.url)
        let host = FilesHost(serverID: TestCore.serverID)
        host.model.navigate(to: [workspace.relative])

        let syntax = await host.validate("broken.yaml")
        guard case .problems(let syntaxProblems) = syntax else {
            #expect(Bool(false), "Malformed YAML should be reported.")
            return
        }
        #expect(syntaxProblems.first?.line == 1)

        let missing = await host.validate("missing.json")
        guard case .problems(let readProblems) = missing else {
            #expect(Bool(false), "A missing document should return an unavailable diagnostic.")
            return
        }
        #expect(readProblems.first?.line == 1)
        #expect(readProblems.first?.message.isEmpty == false)

        let unknownServer = FilesHost(serverID: "missing-server-\(UUID().uuidString)")
        let unknownServerResult = await unknownServer.validate("missing.json")
        guard case .problems(let serverReadProblems) = unknownServerResult else {
            #expect(Bool(false), "A core read failure should return an unavailable diagnostic.")
            return
        }
        #expect(serverReadProblems.first?.line == 1)
        #expect(serverReadProblems.first?.message.isEmpty == false)
    }

    @Test @MainActor func unsupportedValidationDoesNotNeedAWorkspaceFile() async throws {
        let workspace = try TestCore.workspace("validate-unsupported")
        let host = FilesHost(serverID: TestCore.serverID)
        host.model.navigate(to: [workspace.relative])

        let result = await host.validate("missing.toml")

        #expect(isUnsupported(result))
    }

    @Test @MainActor func bundledJsonAndPropertiesSchemasReportProblemsForPaperAndVanilla() throws {
        let store = try bundledSchemaStore()
        let profiles = [(software: "Paper", version: "1.21.10"), (software: "Vanilla", version: "1.20.4")]

        for profile in profiles {
            let jsonSchema = try #require(
                store.schema(forRelativePath: "ops.json", software: profile.software, version: profile.version))
            let jsonEntries = store.entries(of: jsonSchema, version: profile.version)
            let json = FilesHost.validateText(
                "[{\"uuid\":\"00000000-0000-0000-0000-000000000000\",\"name\":\"Test\",\"level\":5,\"bypassesPlayerLimit\":false}]",
                fileName: "ops.json", entries: jsonEntries)
            #expect(problemLines(json) == [1])

            let propertiesSchema = try #require(
                store.schema(
                    forRelativePath: "server.properties", software: profile.software, version: profile.version))
            let propertiesEntries = store.entries(of: propertiesSchema, version: profile.version)
            let properties = FilesHost.validateText(
                "motd=Hello\ngamemode=custom\n", fileName: "server.properties", entries: propertiesEntries)
            #expect(problemLines(properties) == [2])
        }
    }

    @Test @MainActor func yamlSchemaSelectionDependsOnServerSoftware() throws {
        let store = try bundledSchemaStore()
        let paperVersion = "1.21.10"
        let yaml = "anticheat:\n  anti-xray:\n    enabled: maybe\n"
        let paperSchema = try #require(
            store.schema(
                forRelativePath: "config/paper-world-defaults.yml", software: "Paper", version: paperVersion))
        let paperResult = FilesHost.validateText(
            yaml,
            fileName: "paper-world-defaults.yml",
            entries: store.entries(of: paperSchema, version: paperVersion))

        #expect(problemLines(paperResult) == [3])
        #expect(
            store.schema(
                forRelativePath: "config/paper-world-defaults.yml", software: "Vanilla", version: "1.20.4") == nil)
        #expect(isOK(FilesHost.validateText(yaml, fileName: "paper-world-defaults.yml")))
    }

    private func schemaEntry(
        path: String, type: ValueType, min: Double? = nil, max: Double? = nil, values: [String]? = nil
    ) -> SchemaEntry {
        SchemaEntry(
            path: path, type: type, min: min, max: max, values: values,
            doc: LocalizedText(en: "Test value.", ja: "テスト値。"))
    }

    private func bundledSchemaStore() throws -> SchemaStore {
        try SchemaStore(
            directory: TestDirectory.nativeDirectory.appendingPathComponent(
                "Resources/ConfigSchemas", isDirectory: true))
    }

    private func problemLines(_ result: FilesValidation) -> [Int]? {
        guard case .problems(let problems) = result else { return nil }
        return problems.map(\.line)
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
