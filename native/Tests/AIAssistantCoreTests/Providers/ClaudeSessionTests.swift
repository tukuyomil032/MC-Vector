// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Provider argument and session-scoped MCP configuration tests.
// Modified for MC-Vector (2026-12): Ported Core tests and cover the management tools in the generated default permission list. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct ClaudeConfigurationTests {
    private func configuration(policy: AssistantToolPolicy?) -> SessionConfiguration {
        SessionConfiguration(
            provider: .claude,
            executable: URL(fileURLWithPath: "/lab/claude"),
            workingDirectory: URL(fileURLWithPath: "/lab"),
            environment: [:],
            runtimeMode: .supervised,
            interactionMode: .build,
            toolPolicy: policy
        )
    }

    @Test func launchAlwaysUsesPermissionPromptStdio() {
        let arguments = ClaudeSession.launchArguments(
            configuration: configuration(policy: nil), sessionID: "thread", mcpConfigURL: nil)
        #expect(
            arguments == [
                "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                "--include-partial-messages", "--permission-prompt-tool", "stdio",
                "--permission-mode", "default",
                "--session-id", "thread",
            ])
    }

    @Test func explicitPolicyUsesOneAllowedToolsListAndKeepsUserSettings() {
        let policy = AssistantToolPolicy(
            mcpServers: [.stdio(name: "mcvector", command: "/lab/mcp", args: [], env: [:])],
            disableBuiltInTools: true,
            instructions: "Use the MC-Vector tools for server actions.",
            permissions: ["search_plugins": .forbidden]
        )
        let configURL = URL(fileURLWithPath: "/tmp/assistant-lab-mcp/config.json")
        let arguments = ClaudeSession.launchArguments(
            configuration: configuration(policy: policy), sessionID: "thread", mcpConfigURL: configURL)

        #expect(
            arguments == [
                "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                "--include-partial-messages", "--permission-prompt-tool", "stdio",
                "--permission-mode", "default",
                "--tools", "",
                "--allowedTools",
                "mcp__mcvector__get_server_properties", "mcp__mcvector__get_server_settings",
                "mcp__mcvector__get_server_status",
                "mcp__mcvector__list_backups", "mcp__mcvector__list_files", "mcp__mcvector__list_players",
                "mcp__mcvector__list_plugin_versions", "mcp__mcvector__list_plugins",
                "mcp__mcvector__list_server_versions",
                "mcp__mcvector__read_config_file", "mcp__mcvector__read_recent_logs",
                "--disallowedTools", "mcp__mcvector__delete_server", "mcp__mcvector__search_plugins",
                "--append-system-prompt", "Use the MC-Vector tools for server actions.",
                "--mcp-config", configURL.path, "--strict-mcp-config",
                "--session-id", "thread",
            ])
        #expect(!arguments.contains("--setting-sources"))
        #expect(!arguments.contains("--model"))
        #expect(!arguments.contains("--safe-mode"))
    }

    @Test func mcpConfigSerializesOnlyTheProvidedServers() {
        let value = MCPProviderConfig.claude([
            .stdio(name: "local", command: "/lab/server", args: ["--stdio"], env: ["MODE": "test"]),
            .http(name: "remote", url: "https://example.test/mcp", headers: ["X-Test": "yes"]),
        ])

        #expect(value["mcpServers"]?["local"]?["command"]?.string == "/lab/server")
        #expect(value["mcpServers"]?["local"]?["args"]?[0]?.string == "--stdio")
        #expect(value["mcpServers"]?["local"]?["env"]?["MODE"]?.string == "test")
        #expect(value["mcpServers"]?["remote"]?["type"]?.string == "http")
        #expect(value["mcpServers"]?["remote"]?["url"]?.string == "https://example.test/mcp")
        #expect(value["mcpServers"]?["remote"]?["headers"]?["X-Test"]?.string == "yes")
        #expect(value["mcpServers"]?["user-global"] == nil)
    }

    @Test func sessionConfigIsWrittenPrivatelyAndCanBeRemoved() throws {
        let policy = AssistantToolPolicy(mcpServers: [.stdio(name: "local", command: "/lab/server", args: [], env: [:])]
        )
        let configURL = try #require(try MCPProviderConfig.writeSessionConfig(for: .claude, policy: policy))
        let directory = configURL.deletingLastPathComponent()
        defer { MCPProviderConfig.removeSessionConfig(configURL) }

        let config = try #require(JSONValue.parse(try Data(contentsOf: configURL)))
        #expect(config["mcpServers"]?["local"]?["command"]?.string == "/lab/server")
        #expect(
            (try FileManager.default.attributesOfItem(atPath: configURL.path)[.posixPermissions] as? NSNumber)?.intValue
                == 0o600)

        MCPProviderConfig.removeSessionConfig(configURL)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}
