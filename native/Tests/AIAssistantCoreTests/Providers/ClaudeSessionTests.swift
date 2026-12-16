// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Provider argument and session-scoped MCP configuration tests.
// Modified for MC-Vector (2026-12): Ported Core tests and cover the management tools in the generated default permission list. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct ClaudeConfigurationTests {
    @Test func missingResumeSessionRequiresTheExactClaudeDiagnostic() {
        let id = "saved-session"
        #expect(ClaudeSession.isMissingSession("No conversation found with session ID: \(id)", id: id))
        #expect(!ClaudeSession.isMissingSession("No conversation found with session ID: other", id: id))
        #expect(!ClaudeSession.isMissingSession("Could not read conversation \(id): permission denied", id: id))
    }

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

/// What the CLI really sends for a reply that thinks first (seen with Haiku 5.5): one API
/// message as two `assistant` events, `[thinking]` then `[text]`, each block at index 0; the
/// text block's stream starts after the thinking event, and the message ends with message_stop.
@MainActor struct ClaudeStreamBlockTests {
    private func events(_ lines: [String]) -> [ProviderEvent] {
        let session = ClaudeSession(
            configuration: SessionConfiguration(
                provider: .claude, executable: URL(fileURLWithPath: "/lab/claude"),
                workingDirectory: URL(fileURLWithPath: "/lab"), environment: [:], runtimeMode: .supervised,
                interactionMode: .build, toolPolicy: nil))
        var events: [ProviderEvent] = []
        session.onEvent = { events.append($0) }
        for line in lines { session.handle(JSONValue.parse(line) ?? .null) }
        return events
    }

    private static func stream(_ event: String) -> String { #"{"type":"stream_event","event":"# + event + "}" }

    @Test func aSplitReplyKeepsItsTextApartFromItsThinking() {
        let events = events([
            Self.stream(#"{"type":"message_start","message":{"id":"msg"}}"#),
            Self.stream(#"{"type":"content_block_start","index":0,"content_block":{"type":"thinking"}}"#),
            #"{"type":"assistant","message":{"id":"msg","content":[{"type":"thinking","thinking":""}]}}"#,
            Self.stream(#"{"type":"content_block_stop","index":0}"#),
            Self.stream(#"{"type":"content_block_start","index":1,"content_block":{"type":"text"}}"#),
            Self.stream(#"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"OK"}}"#),
            #"{"type":"assistant","message":{"id":"msg","content":[{"type":"text","text":"OK"}]}}"#,
            Self.stream(#"{"type":"message_stop"}"#),
            Self.stream(#"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"late"}}"#),
        ])
        var reasoning: [String] = []
        var deltas: [String] = []
        var completed: [String] = []
        for event in events {
            switch event {
            case .reasoningCompleted(let id, _): reasoning.append(id)
            case .messageDelta(let id, _): deltas.append(id)
            case .messageCompleted(let id, _): completed.append(id)
            default: break
            }
        }
        #expect(reasoning == ["msg-0"])
        #expect(deltas == ["msg-1"])
        #expect(completed == ["msg-1"])
    }

    @Test func blocksOfASplitReplyWithoutStreamEventsStillGetTheirOwnIDs() {
        let events = events([
            #"{"type":"assistant","message":{"id":"msg","content":[{"type":"thinking","thinking":"hm"}]}}"#,
            #"{"type":"assistant","message":{"id":"msg","content":[{"type":"text","text":"OK"}]}}"#,
            #"{"type":"assistant","message":{"id":"next","content":[{"type":"text","text":"Again"}]}}"#,
        ])
        let ids = events.compactMap { event -> String? in
            switch event {
            case .reasoningCompleted(let id, _), .messageCompleted(let id, _): id
            default: nil
            }
        }
        #expect(ids == ["msg-0", "msg-1", "next-0"])
    }
}
