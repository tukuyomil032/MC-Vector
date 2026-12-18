// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Added per-session Claude and Codex MCP configuration, HTTP servers with a bearer token passed by environment variable, and the MC-Vector management tool permissions. Not the original Droppy Code.
import Foundation

public enum MCPServerSpec: Sendable, Equatable, Identifiable {
    case stdio(name: String, command: String, args: [String], env: [String: String])
    case http(name: String, url: String, headers: [String: String])

    public var id: String {
        switch self {
        case .stdio(let name, _, _, _), .http(let name, _, _): name
        }
    }
}

public enum ToolPermission: String, Codable, CaseIterable, Sendable {
    case auto
    case approve
    case alwaysConfirm
    case forbidden

    public static func defaultPermission(for toolName: String) -> ToolPermission {
        switch toolName {
        case "get_server_properties", "read_config_file", "search_plugins", "list_plugins", "read_recent_logs",
            "get_server_status", "list_players", "list_backups", "get_server_settings", "list_server_versions",
            "list_plugin_versions", "list_files":
            .auto
        case "remove_plugin", "stop_server", "restore_backup", "upgrade_server", "trash_files":
            .alwaysConfirm
        case "update_server_properties", "write_config_file", "install_plugin", "start_server", "restart_server",
            "send_command",
            "create_server", "update_player_list", "create_backup", "update_server_settings", "update_plugins",
            "toggle_plugin", "create_file_entry", "move_files", "rename_file", "clone_server":
            .approve
        default:
            .forbidden
        }
    }
}

public struct AssistantToolPolicy: Sendable, Equatable {
    public var mcpServers: [MCPServerSpec]
    public var disableBuiltInTools: Bool
    public var instructions: String
    public var permissions: [String: ToolPermission]

    public init(
        mcpServers: [MCPServerSpec] = [],
        disableBuiltInTools: Bool = false,
        instructions: String = "",
        permissions: [String: ToolPermission] = [:]
    ) {
        self.mcpServers = mcpServers
        self.disableBuiltInTools = disableBuiltInTools
        self.instructions = instructions
        self.permissions = permissions
    }

    public func permission(for toolName: String) -> ToolPermission {
        let bareName = Self.bareToolName(toolName)
        return permissions[toolName] ?? permissions[bareName] ?? .defaultPermission(for: bareName)
    }

    public static func bareToolName(_ toolName: String) -> String {
        let parts = toolName.split(separator: "__", omittingEmptySubsequences: false)
        guard parts.count >= 3, parts[0] == "mcp" else { return toolName }
        return parts.dropFirst(2).joined(separator: "__")
    }

    func toolNames(with permission: ToolPermission) -> [String] {
        let names = Set(ToolPermission.defaultToolNames + permissions.keys.map(Self.bareToolName))
        return names.filter { self.permission(for: $0) == permission }.sorted()
    }
}

enum MCPProviderConfig {
    static func claude(_ servers: [MCPServerSpec]) -> JSONValue {
        .object([
            "mcpServers": .object(
                Dictionary(
                    servers.compactMap { server in
                        guard !server.id.isEmpty else { return nil }
                        return (server.id, claudeEntry(server))
                    }, uniquingKeysWith: { _, last in last }))
        ])
    }

    static func codex(_ servers: [MCPServerSpec], policy: AssistantToolPolicy? = nil) -> JSONValue {
        let policy = policy ?? AssistantToolPolicy()
        let bearerEnvironmentNames = codexBearerEnvironmentNames(for: servers)
        return .object([
            "mcp_servers": .object(
                Dictionary(
                    servers.compactMap { server in
                        guard !server.id.isEmpty else { return nil }
                        return (
                            server.id,
                            codexEntry(
                                server, policy: policy, bearerTokenEnvironmentName: bearerEnvironmentNames[server.id])
                        )
                    }, uniquingKeysWith: { _, last in last }))
        ])
    }

    /// Adds HTTP MCP bearer tokens to the Codex app-server environment and refers to them by
    /// name in its config. Tokens stay out of the JSON config, command line, and persisted settings.
    static func codexLaunchEnvironment(_ environment: [String: String], policy: AssistantToolPolicy?) -> [String:
        String]
    {
        guard let policy else { return environment }
        var launchEnvironment = environment
        let names = codexBearerEnvironmentNames(for: policy.mcpServers)
        for server in policy.mcpServers {
            guard let envName = names[server.id],
                case .http(_, _, let headers) = server,
                let token = bearerToken(in: headers)
            else { continue }
            launchEnvironment[envName] = token
        }
        return launchEnvironment
    }

    /// Per-thread app-server overrides; built-in tools are restricted only by an explicit policy.
    static func codexThreadConfig(_ policy: AssistantToolPolicy?) -> JSONValue {
        guard let policy else { return .object([:]) }
        var config: [String: JSONValue] = [:]
        if policy.disableBuiltInTools {
            config["sandbox_mode"] = .string("read-only")
            // Keys from the Codex config reference (learn.chatgpt.com/docs/config-file/config-reference),
            // each checked against 0.174.0 by listing the tools a session sees:
            // shell_tool removes exec_command; code_mode_host stops `exec` from running;
            // agents.enabled removes spawn_agent and friends; plugins._default removes
            // plugin-bundled MCP servers (cua_repl); apps._default removes connectors.
            config["features"] = .object(
                Dictionary(
                    uniqueKeysWithValues: [
                        "shell_tool", "code_mode", "code_mode_only", "plugins", "apps",
                        "multi_agent", "view_image", "image_generation", "request_permissions_tool",
                    ].map { ($0, JSONValue.bool(false)) }
                ).merging(
                    [
                        "code_mode_host": .object([
                            "enabled": .bool(false), "disable_in_process_fallback": .bool(false),
                        ])
                    ], uniquingKeysWith: { _, last in last }))
            config["agents"] = .object(["enabled": .bool(false)])
            config["plugins"] = .object(["_default": .object(["enabled": .bool(false)])])
            config["apps"] = .object(["_default": .object(["enabled": .bool(false)])])
            config["web_search"] = .string("disabled")
        }
        config["mcp_servers"] = codex(policy.mcpServers, policy: policy)["mcp_servers"] ?? .object([:])
        return .object(config)
    }

    /// The same overrides as `codexThreadConfig`, as `codex app-server -c key=value` arguments.
    /// Every leaf gets its own dotted key (`features.shell_tool=false`), the form the Codex docs
    /// use: an inline table for `features` or `mcp_servers` would stand in for the user's whole
    /// table. Only MC-Vector's own MCP servers go in as whole entries, since they are new.
    static func codexLaunchOverrides(_ policy: AssistantToolPolicy) -> [String] {
        guard let config = codexThreadConfig(policy).object else { return [] }
        var pairs: [(String, JSONValue)] = []
        func flatten(_ value: JSONValue, path: [String]) {
            if path.count == 2, path[0] == "mcp_servers" {
                pairs.append((path.map(tomlKey).joined(separator: "."), value))
            } else if let fields = value.object, !fields.isEmpty {
                for key in fields.keys.sorted() { flatten(fields[key]!, path: path + [key]) }
            } else {
                pairs.append((path.map(tomlKey).joined(separator: "."), value))
            }
        }
        for key in config.keys.sorted() { flatten(config[key]!, path: [key]) }
        return pairs.flatMap { ["-c", "\($0.0)=\(toml($0.1))"] }
    }

    /// A TOML value for a JSON value: inline tables for objects, arrays as arrays.
    static func toml(_ value: JSONValue) -> String {
        switch value {
        case .null: return "\"\""
        case .bool(let bool): return bool ? "true" : "false"
        case .int(let int): return String(int)
        case .double(let double): return String(double)
        case .string(let string): return tomlString(string)
        case .array(let items): return "[" + items.map(toml).joined(separator: ", ") + "]"
        case .object(let fields):
            let pairs = fields.keys.sorted().map { "\(tomlKey($0)) = \(toml(fields[$0]!))" }
            return "{" + pairs.joined(separator: ", ") + "}"
        }
    }

    private static func tomlString(_ string: String) -> String {
        var escaped = ""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\\": escaped += "\\\\"
            case "\"": escaped += "\\\""
            case "\n": escaped += "\\n"
            case "\r": escaped += "\\r"
            case "\t": escaped += "\\t"
            default:
                if scalar.value < 0x20 {
                    escaped += String(format: "\\u%04X", scalar.value)
                } else {
                    escaped.unicodeScalars.append(scalar)
                }
            }
        }
        return "\"" + escaped + "\""
    }

    /// One component of a dotted `-c` key path (bare when TOML allows it, quoted otherwise).
    static func tomlKeyComponent(_ key: String) -> String { tomlKey(key) }

    /// Bare keys when TOML allows them, quoted otherwise.
    private static func tomlKey(_ key: String) -> String {
        let bare = key.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "_" || $0 == "-"
        }
        return bare && !key.isEmpty ? key : tomlString(key)
    }

    /// Writes a private, session-only provider configuration. The caller removes the
    /// returned directory when the provider process stops.
    static func writeSessionConfig(for provider: ProviderKind, policy: AssistantToolPolicy?) throws -> URL? {
        guard let policy else { return nil }
        let config: JSONValue
        switch provider {
        case .claude: config = claude(policy.mcpServers)
        case .codex: config = codex(policy.mcpServers, policy: policy)
        case .appleIntelligence: return nil
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("assistant-lab-mcp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = root.appendingPathComponent("config.json")
        do {
            try config.data(pretty: true).write(to: file, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
            return file
        } catch {
            try? FileManager.default.removeItem(at: root)
            throw error
        }
    }

    static func removeSessionConfig(_ file: URL?) {
        guard let file else { return }
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private static func claudeEntry(_ server: MCPServerSpec) -> JSONValue {
        switch server {
        case .stdio(_, let command, let args, let env):
            var entry: [String: JSONValue] = ["command": .string(command), "args": .array(args.map(JSONValue.string))]
            if !env.isEmpty { entry["env"] = .object(env.mapValues(JSONValue.string)) }
            return .object(entry)
        case .http(_, let url, let headers):
            var entry: [String: JSONValue] = ["type": .string("http"), "url": .string(url)]
            if !headers.isEmpty { entry["headers"] = .object(headers.mapValues(JSONValue.string)) }
            return .object(entry)
        }
    }

    private static func codexEntry(
        _ server: MCPServerSpec,
        policy: AssistantToolPolicy,
        bearerTokenEnvironmentName: String?
    ) -> JSONValue {
        var entry: [String: JSONValue]
        switch server {
        case .stdio(_, let command, let args, let env):
            entry = ["command": .string(command), "args": .array(args.map(JSONValue.string))]
            if !env.isEmpty { entry["env"] = .object(env.mapValues(JSONValue.string)) }
        case .http(_, let url, let headers):
            entry = ["url": .string(url)]
            let hasBearerToken = bearerToken(in: headers) != nil
            let httpHeaders = headers.filter {
                !hasBearerToken || $0.key.caseInsensitiveCompare("Authorization") != .orderedSame
            }
            if !httpHeaders.isEmpty { entry["http_headers"] = .object(httpHeaders.mapValues(JSONValue.string)) }
            if hasBearerToken, let bearerTokenEnvironmentName {
                entry["bearer_token_env_var"] = .string(bearerTokenEnvironmentName)
            }
        }
        let permitted = Set(
            ToolPermission.defaultToolNames + policy.permissions.keys.map(AssistantToolPolicy.bareToolName))
        let enabled = permitted.filter { policy.permission(for: $0) != .forbidden }.sorted()
        let forbidden = permitted.filter { policy.permission(for: $0) == .forbidden }.sorted()
        entry["enabled_tools"] = .array(enabled.map(JSONValue.string))
        if !forbidden.isEmpty { entry["disabled_tools"] = .array(forbidden.map(JSONValue.string)) }
        entry["default_tools_approval_mode"] = .string("prompt")
        // Codex 0.174 offers MCP tools inside Code Mode (`exec`) and tool search by default.
        // With Code Mode switched off they were out of reach, so keep them on the direct
        // surface only (config reference: mcp_servers.<id>.omit_tools_from).
        if policy.disableBuiltInTools {
            entry["omit_tools_from"] = .array([.string("code_mode"), .string("deferred")])
        }
        entry["tools"] = .object(
            Dictionary(
                enabled.map { name in
                    let permission = policy.permission(for: name)
                    let mode: String =
                        switch permission {
                        case .auto: "auto"
                        case .approve, .alwaysConfirm: "prompt"
                        case .forbidden: "prompt"
                        }
                    return (name, JSONValue.object(["approval_mode": .string(mode)]))
                }, uniquingKeysWith: { _, last in last }))
        return .object(entry)
    }

    private static func codexBearerEnvironmentNames(for servers: [MCPServerSpec]) -> [String: String] {
        let authenticatedServerIDs = Set(
            servers.compactMap { server -> String? in
                guard case .http(let name, _, let headers) = server,
                    !name.isEmpty,
                    bearerToken(in: headers) != nil
                else { return nil }
                return name
            }
        ).sorted()
        return Dictionary(
            uniqueKeysWithValues: authenticatedServerIDs.enumerated().map { index, name in
                (name, index == 0 ? "MCPKIT_BEARER_TOKEN" : "MCPKIT_BEARER_TOKEN_\(index + 1)")
            })
    }

    private static func bearerToken(in headers: [String: String]) -> String? {
        guard
            let key = headers.keys.sorted().first(where: { $0.caseInsensitiveCompare("Authorization") == .orderedSame }
            ),
            let authorization = headers[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
            let separator = authorization.firstIndex(where: \.isWhitespace),
            authorization[..<separator].caseInsensitiveCompare("Bearer") == .orderedSame
        else { return nil }
        let token = authorization[separator...].trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    static func claudeToolName(server: String, tool: String) -> String { "mcp__\(server)__\(tool)" }
}

extension ToolPermission {
    fileprivate static let defaultToolNames = [
        "get_server_properties", "read_config_file", "search_plugins", "list_plugins", "read_recent_logs",
        "update_server_properties", "write_config_file", "install_plugin", "remove_plugin",
        "get_server_status", "start_server", "stop_server", "restart_server", "send_command", "create_server",
        "list_players", "update_player_list", "list_backups", "create_backup", "restore_backup",
        "get_server_settings", "update_server_settings", "list_server_versions", "upgrade_server",
        "list_plugin_versions", "update_plugins", "toggle_plugin", "list_files", "create_file_entry",
        "move_files", "rename_file", "trash_files", "clone_server", "delete_server",
    ]
}
