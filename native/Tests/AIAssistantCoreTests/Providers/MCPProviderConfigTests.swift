// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): Ported Core tests and cover all MC-Vector management approval defaults. Not the original Droppy Code.
import Testing

@testable import AIAssistantCore

struct ToolPermissionTests {
    @Test func defaultsSeparateReadsWritesDestructiveActionsAndUnknownTools() {
        #expect(ToolPermission.defaultPermission(for: "get_server_properties") == .auto)
        #expect(ToolPermission.defaultPermission(for: "write_config_file") == .approve)
        #expect(ToolPermission.defaultPermission(for: "remove_plugin") == .alwaysConfirm)
        #expect(ToolPermission.defaultPermission(for: "stop_server") == .alwaysConfirm)
        #expect(ToolPermission.defaultPermission(for: "unlisted_tool") == .forbidden)
        #expect(ToolPermission.defaultPermission(for: "create_server") == .approve)
    }

    @Test func managementToolsUseTheIntendedApprovalLevels() {
        let expected: [(String, ToolPermission)] = [
            ("list_players", .auto), ("list_backups", .auto), ("get_server_settings", .auto),
            ("list_server_versions", .auto), ("list_plugin_versions", .auto), ("list_files", .auto),
            ("restore_backup", .alwaysConfirm), ("upgrade_server", .alwaysConfirm), ("trash_files", .alwaysConfirm),
            ("update_player_list", .approve), ("create_backup", .approve), ("update_server_settings", .approve),
            ("update_plugins", .approve), ("toggle_plugin", .approve), ("create_file_entry", .approve),
            ("move_files", .approve), ("rename_file", .approve), ("clone_server", .approve),
            ("delete_server", .forbidden),
        ]

        for (toolName, permission) in expected {
            #expect(ToolPermission.defaultPermission(for: toolName) == permission)
        }
    }

    @Test func policyOverridesDefaultsForBareAndQualifiedNames() {
        let policy = AssistantToolPolicy(permissions: [
            "write_config_file": .alwaysConfirm,
            "mcp__mcvector__get_server_properties": .approve,
        ])

        #expect(policy.permission(for: "mcp__mcvector__write_config_file") == .alwaysConfirm)
        #expect(policy.permission(for: "mcp__mcvector__get_server_properties") == .approve)
        #expect(policy.permission(for: "mcp__mcvector__remove_plugin") == .alwaysConfirm)
    }
}

@MainActor struct CodexLaunchRestrictionTests {
    /// Each gate is its own dotted `-c` key (the documented form); an inline `features={...}`
    /// table would stand in for the user's whole `[features]` table.
    @Test func restrictedLaunchIncludesIndependentToolGates() {
        let args = MCPProviderConfig.codexLaunchOverrides(AssistantToolPolicy(disableBuiltInTools: true))
        let values = Set(args.filter { $0 != "-c" })
        for key in [
            "shell_tool", "code_mode", "code_mode_only", "plugins", "apps", "multi_agent", "view_image",
            "image_generation", "request_permissions_tool",
        ] {
            #expect(values.contains("features.\(key)=false"))
        }
        #expect(values.contains("features.code_mode_host.enabled=false"))
        #expect(values.contains("agents.enabled=false"))
        #expect(values.contains("plugins._default.enabled=false"))
        #expect(values.contains("apps._default.enabled=false"))
        #expect(values.contains("web_search=\"disabled\""))
        #expect(!args.contains { $0.hasPrefix("features={") })
    }

    @Test func userServerDisableUsesTheDocumentedDottedKey() {
        #expect(CodexSession.disableOverride(for: "node_repl") == "mcp_servers.node_repl.enabled=false")
        #expect(CodexSession.disableOverride(for: "my server") == "mcp_servers.\"my server\".enabled=false")
    }
}

struct HTTPServerConfigurationTests {
    private let policy = AssistantToolPolicy(
        mcpServers: [
            .http(name: "mcvector", url: "http://127.0.0.1:5555/mcp", headers: ["Authorization": "Bearer secret-token"])
        ],
        disableBuiltInTools: true
    )

    @Test func appleIntelligenceDoesNotWriteMCPConfiguration() throws {
        let configuration = try MCPProviderConfig.writeSessionConfig(for: .appleIntelligence, policy: policy)
        defer { MCPProviderConfig.removeSessionConfig(configuration) }
        #expect(configuration == nil)
    }

    @Test func codexPassesTheBearerTokenByEnvironmentVariableOnly() {
        let config = MCPProviderConfig.codex(policy.mcpServers, policy: policy)
        let entry = config["mcp_servers"]?["mcvector"]
        #expect(entry?["url"]?.string == "http://127.0.0.1:5555/mcp")
        #expect(entry?["bearer_token_env_var"]?.string == "MCPKIT_BEARER_TOKEN")
        #expect(entry?["http_headers"] == nil)
        #expect(!config.prettyString.contains("secret-token"))

        let environment = MCPProviderConfig.codexLaunchEnvironment(["PATH": "/bin"], policy: policy)
        #expect(environment["MCPKIT_BEARER_TOKEN"] == "secret-token")
        #expect(environment["PATH"] == "/bin")
        #expect(!MCPProviderConfig.codexLaunchOverrides(policy).joined(separator: " ").contains("secret-token"))
    }

    @Test func claudeKeepsTheAuthorizationHeader() {
        let entry = MCPProviderConfig.claude(policy.mcpServers)["mcpServers"]?["mcvector"]
        #expect(entry?["type"]?.string == "http")
        #expect(entry?["headers"]?["Authorization"]?.string == "Bearer secret-token")
    }

    @Test func otherHeadersStayAsHTTPHeaders() {
        let servers: [MCPServerSpec] = [
            .http(
                name: "remote", url: "https://example.test/mcp",
                headers: ["Authorization": "Bearer t", "X-Test": "yes"])
        ]
        let entry = MCPProviderConfig.codex(servers)["mcp_servers"]?["remote"]
        #expect(entry?["http_headers"]?["X-Test"]?.string == "yes")
        #expect(entry?["http_headers"]?["Authorization"] == nil)
    }
}
