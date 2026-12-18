// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Ported Core tests to the native module and source-mirrored layout. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct CodexConfigurationTests {
    @Test func missingResumeThreadRequiresTheExactCodexDiagnostic() {
        let diagnostic = "no rollout found for thread id saved-thread"
        #expect(CodexSession.isMissingThread(RPCError(code: -32600, message: diagnostic), id: "saved-thread"))
        #expect(!CodexSession.isMissingThread(RPCError(code: -32600, message: diagnostic), id: "other"))
        #expect(!CodexSession.isMissingThread(RPCError(code: -32603, message: diagnostic), id: "saved-thread"))
        #expect(!CodexSession.isMissingThread(RPCError(code: -32600, message: "Invalid model"), id: "saved-thread"))
    }

    private func session(policy: AssistantToolPolicy?) -> CodexSession {
        CodexSession(
            configuration: SessionConfiguration(
                provider: .codex, executable: nil, workingDirectory: URL(fileURLWithPath: "/lab"), environment: [:],
                runtimeMode: .fullAccess, interactionMode: .build, toolPolicy: policy))
    }
    @Test func noPolicyKeepsProviderConfiguration() {
        let params = session(policy: nil).threadParameters
        #expect(params["config"] == nil)
        #expect(params["sandbox"]?.string == "danger-full-access")
    }
    @Test func policyScopesMCPAndDisablesBuiltInShell() {
        let policy = AssistantToolPolicy(
            mcpServers: [
                .stdio(name: "server", command: "/lab/mcp", args: ["--stdio"], env: ["MODE": "test"]),
                .http(name: "remote", url: "https://example.test/mcp", headers: ["X-Test": "yes"]),
            ], disableBuiltInTools: true, instructions: "Use only the configured server tools.",
            permissions: [
                "get_server_properties": .auto,
                "remove_plugin": .alwaysConfirm,
                "restart_server": .forbidden,
            ])
        let params = session(policy: policy).threadParameters
        #expect(params["sandbox"]?.string == "read-only")
        let config = params["config"]
        let serverConfig = config?["mcp_servers"]?["server"]
        let enabledTools = serverConfig?["enabled_tools"]?.array?.compactMap(\.string) ?? []
        let disabledTools = serverConfig?["disabled_tools"]?.array?.compactMap(\.string) ?? []
        #expect(config?["sandbox_mode"]?.string == "read-only")
        #expect(config?["features"]?["shell_tool"]?.bool == false)
        #expect(config?["features"]?["multi_agent"]?.bool == false)
        #expect(params["developerInstructions"]?.string == "Use only the configured server tools.")
        #expect(config?["mcp_servers"]?["server"]?["command"]?.string == "/lab/mcp")
        #expect(config?["mcp_servers"]?["server"]?["args"]?.array?.first?.string == "--stdio")
        #expect(config?["mcp_servers"]?["server"]?["env"]?["MODE"]?.string == "test")
        #expect(config?["mcp_servers"]?["server"]?["default_tools_approval_mode"]?.string == "prompt")
        #expect(
            config?["mcp_servers"]?["server"]?["tools"]?["get_server_properties"]?["approval_mode"]?.string == "auto")
        #expect(config?["mcp_servers"]?["server"]?["tools"]?["remove_plugin"]?["approval_mode"]?.string == "prompt")
        #expect(!enabledTools.contains("restart_server"))
        #expect(disabledTools.contains("restart_server"))
        #expect(config?["mcp_servers"]?["remote"]?["http_headers"]?["X-Test"]?.string == "yes")
    }
    @Test func mcpOnlyPolicyLeavesBuiltInToolsConfiguredNormally() {
        let params = session(policy: AssistantToolPolicy()).threadParameters
        #expect(params["sandbox"]?.string == "danger-full-access")
        #expect(params["config"]?["features"] == nil)
    }
}

@MainActor struct CodexToolRestrictionTests {
    private func session(restricted: Bool = true) -> CodexSession {
        CodexSession(
            configuration: SessionConfiguration(
                provider: .codex, executable: nil,
                workingDirectory: URL(fileURLWithPath: "/lab"), environment: [:], runtimeMode: .fullAccess,
                interactionMode: .build, toolPolicy: AssistantToolPolicy(disableBuiltInTools: restricted)))
    }

    @Test func foreignAndUnknownApprovalsDeclineWithoutCards() {
        let session = session()
        let requests: [(String, JSONValue, JSONValue)] = [
            ("item/tool/requestApproval", ["tool": "mcp__droppy__run_command"], ["decision": "decline"]),
            ("item/mcpToolCall/requestApproval", ["server": "droppy", "tool": "run_command"], ["decision": "decline"]),
            (
                "item/tool/requestApproval", ["server": "droppy", "tool": "mcp__mcvector__start_server"],
                ["decision": "decline"]
            ),
            ("item/tool/requestApproval", [:], ["decision": "decline"]),
            ("item/commandExecution/requestApproval", [:], ["decision": "decline"]),
            ("item/fileChange/requestApproval", [:], ["decision": "decline"]),
            ("item/permissions/requestApproval", [:], ["permissions": [:], "scope": "turn"]),
            (
                "mcpServer/elicitation/request",
                ["serverName": "cua_repl", "_meta": ["codex_approval_kind": "mcp_tool_call", "tool_name": "js"]],
                ["action": "decline"]
            ),
            ("mcpServer/elicitation/request", ["serverName": "mcvector"], ["action": "decline"]),
        ]
        var notices: [String] = []
        var cards = 0
        session.onEvent = { event in
            if case .notice(let notice) = event { notices.append(notice.message) }
            if case .approval = event { cards += 1 }
        }
        for (index, request) in requests.enumerated() {
            #expect(session.restrictedToolResponse(request.0, request.1) == request.2)
            session.handleRequest(.int(index), request.0, request.1)
        }
        #expect(cards == 0)
        #expect(notices == Array(repeating: "MC-Vector 以外の道具は使えません。", count: requests.count))
    }

    @Test func mcvectorApprovalsRemainAvailable() {
        let session = session()
        let allowed: [JSONValue] = [
            ["tool": "mcp__mcvector__start_server"],
            ["serverName": "mcvector", "tool": "start_server"],
        ]
        for params in allowed {
            #expect(session.restrictedToolResponse("item/tool/requestApproval", params) == nil)
        }
        #expect(
            session.restrictedToolResponse(
                "mcpServer/elicitation/request",
                [
                    "serverName": "mcvector",
                    "_meta": ["codex_approval_kind": "mcp_tool_call", "tool_name": "start_server"],
                ]) == nil)
        #expect(
            self.session(restricted: false).restrictedToolResponse("item/commandExecution/requestApproval", [:]) == nil)
    }
}

/// `CodexSession.modelOptions(from:)` is main-actor isolated, like the session.
@MainActor
struct CodexModelListTests {
    @Test func eachModelKeepsItsDescription() throws {
        let reply = try #require(
            JSONValue.parse(
                #"""
                {"data": [
                  {"id": "gpt-6.2-sol", "displayName": "GPT-6.2-Sol", "description": "Frontier model for hard work",
                   "supportedReasoningEfforts": [{"reasoningEffort": "low"}, {"reasoningEffort": "high"}],
                   "defaultReasoningEffort": "low", "isDefault": true},
                  {"id": "hidden-one", "hidden": true}
                ]}
                """#))
        let models = CodexSession.modelOptions(from: reply)
        #expect(models.map(\.id) == ["gpt-6.2-sol"])
        #expect(models.first?.detail == "Frontier model for hard work")
        #expect(models.first?.efforts == ["low", "high"])
    }

    @Test func aModelWithoutADescriptionHasNone() throws {
        let reply = try #require(JSONValue.parse(#"{"data": [{"id": "m", "displayName": "M"}]}"#))
        #expect(CodexSession.modelOptions(from: reply).first?.detail == nil)
    }
}

@MainActor struct CodexMCPDiscoveryTests {
    private let executable = URL(fileURLWithPath: "/codex")

    private nonisolated static func processOutput(_ status: Int32 = 0, stdout: String = "[]", stderr: String = "")
        -> ProcessOutput
    {
        ProcessOutput(status: status, stdout: Data(stdout.utf8), stderr: Data(stderr.utf8))
    }

    private func discoveryError(using runner: @escaping CodexMCPCommandRunner) async -> CodexMCPDiscoveryError? {
        do {
            _ = try await CodexSession.userMCPServers(executable: executable, environment: [:], runner: runner)
            return nil
        } catch let error as CodexMCPDiscoveryError {
            return error
        } catch {
            return nil
        }
    }

    @Test func distinguishesLaunchTimeoutExitAndMissingNodeFailures() async {
        let launch = await discoveryError { _, _, _ in throw ProcessOutputError.launchFailed }
        let timeout = await discoveryError { _, _, _ in throw ProcessOutputError.timedOut }
        let exitCode = await discoveryError { _, _, _ in Self.processOutput(23, stderr: "private diagnostic") }
        let missingNode = await discoveryError {
            _, _, _ in Self.processOutput(127, stderr: "pnpm: line 109: exec: node: not found\nTOKEN=hidden")
        }

        #expect(launch == .launchFailed)
        #expect(timeout == .timedOut)
        #expect(exitCode == .exitCode(23))
        #expect(missingNode == .nodeMissing)
        #expect(
            CodexSession.localizedMCPDiscoveryError(.nodeMissing, localizer: nil)
                == "pnpm could not find Node.js while checking Codex MCP servers."
        )
    }

    @Test func invalidJSONDoesNotExposeTheCommandOutput() async {
        let error = await discoveryError { _, _, _ in
            Self.processOutput(stdout: "not json; TOKEN=hidden")
        }
        let message = CodexSession.localizedMCPDiscoveryError(.invalidJSON, localizer: nil)

        #expect(error == .invalidJSON)
        #expect(!message.contains("TOKEN"))
    }

    @Test func emptyListIsAValidEmptyResult() async throws {
        let servers = try await CodexSession.userMCPServers(
            executable: executable,
            environment: [:],
            runner: { _, _, _ in Self.processOutput() }
        )

        #expect(servers.isEmpty)
    }

    @Test func filtersPluginServersThatRejectConfigOverrides() async throws {
        let servers = try await CodexSession.userMCPServers(
            executable: executable,
            environment: [:],
            runner: { _, arguments, _ in
                if arguments.contains("-c") {
                    return Self.processOutput(1, stderr: "invalid transport")
                }
                return Self.processOutput(stdout: #"[{"name":"plugin_server"}]"#)
            }
        )

        #expect(servers.isEmpty)
    }

    @Test func parsesLargeOutputWithoutTruncation() async throws {
        let temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("CodexSessionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporaryDirectory) }

        let name = String(repeating: "x", count: 128 * 1024)
        let scriptURL = temporaryDirectory.appendingPathComponent("fake-codex")
        let script = """
            #!/bin/sh
            if [ "$4" = "-c" ]; then
              printf '%s' '[]'
            else
              printf '%s' '[{"name":"\(name)"}]'
            fi
            """
        try Data(script.utf8).write(to: scriptURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let servers = try await CodexSession.userMCPServers(executable: scriptURL, environment: [:])

        #expect(servers == [name])
    }

    @Test func discoveryErrorsUseTheLocalizationCallback() {
        let message = CodexSession.localizedMCPDiscoveryError(
            .exitCode(23),
            localizer: { key, arguments in
                "\(key): \(arguments["status"] ?? "")"
            })

        #expect(message == "native.assistant.codex.mcpDiscovery.exitCode: 23")
    }
}
