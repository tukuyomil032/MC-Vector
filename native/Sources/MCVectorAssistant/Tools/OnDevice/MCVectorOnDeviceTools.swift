// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import MCPKit

struct MCVectorOnDeviceToolDefinition: Sendable, Equatable {
    let name: String
    let description: String
    let argumentGuide: String
    let mutates: Bool

    var characterCount: Int { name.count + description.count + argumentGuide.count }
}

enum MCVectorOnDeviceToolCatalog {
    static let definitions: [MCVectorOnDeviceToolDefinition] = [
        .init(
            name: "get_server_status", description: "Read the current server status.", argumentGuide: "", mutates: false
        ),
        .init(
            name: "read_recent_logs", description: "Read a short excerpt from the newest server logs.",
            argumentGuide: "Number of recent lines to read, from 1 to 40.", mutates: false),
        .init(
            name: "list_players", description: "List players known to the server.", argumentGuide: "", mutates: false),
        .init(
            name: "list_plugins", description: "List plugins and mods installed on the server.", argumentGuide: "",
            mutates: false),
        .init(name: "list_backups", description: "List available server backups.", argumentGuide: "", mutates: false),
        .init(name: "start_server", description: "Start the server.", argumentGuide: "", mutates: true),
        .init(
            name: "stop_server", description: "Stop the server and disconnect online players.", argumentGuide: "",
            mutates: true),
        .init(
            name: "restart_server", description: "Restart the server and disconnect online players.", argumentGuide: "",
            mutates: true),
        .init(
            name: "create_backup", description: "Create a backup of the server.",
            argumentGuide: "Optional name for the backup.", mutates: true),
    ]

    static let totalCharacterCount = definitions.reduce(0) { $0 + $1.characterCount }

    static func definition(named name: String) -> MCVectorOnDeviceToolDefinition? {
        definitions.first { $0.name == name }
    }
}

enum MCVectorOnDeviceToolArguments {
    static func recentLogs(lines: Int) -> MCPValue { .object(["lines": .int(min(max(lines, 1), 40))]) }
    /// No name means no key: a `null` the CLIs never send made the approval card's preview fail.
    static func createBackup(name: String?) -> MCPValue {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return .object([:])
        }
        return .object(["name": .string(name)])
    }
}

/// Converts an MCP tool result to the concise text returned to an on-device model.
func mcVectorOnDeviceToolText(_ result: MCPToolResult, toolName: String) -> String {
    var text = result.isError ? "Error: \(result.text)" : result.text
    guard toolName == "read_recent_logs" else { return text }

    let lastLines = text.split(separator: "\n", omittingEmptySubsequences: false).suffix(40).joined(separator: "\n")
    text = String(lastLines.suffix(2_000))
    return text
}

#if canImport(FoundationModels)
    import FoundationModels

    @available(macOS 26, *)
    struct MCVectorOnDeviceTools: OnDeviceToolProviding {
        let context: MCVectorToolContext

        @MainActor
        func tools(host: OnDeviceToolHost, readingOnly: Bool) -> [any Tool] {
            let tools: [any Tool] = [
                GetServerStatus(context: context, host: host), ReadRecentLogs(context: context, host: host),
                ListPlayers(context: context, host: host), ListPlugins(context: context, host: host),
                ListBackups(context: context, host: host), StartServer(context: context, host: host),
                StopServer(context: context, host: host), RestartServer(context: context, host: host),
                CreateBackup(context: context, host: host),
            ]
            guard readingOnly else { return tools }
            return tools.filter { MCVectorOnDeviceToolCatalog.definition(named: $0.name)?.mutates == false }
        }

        @Generable
        struct EmptyArguments {}

        @Generable
        struct LogArguments {
            @Guide(description: "Number of recent lines to read, from 1 to 40.", .range(1...40))
            var lines: Int = 40
        }

        @Generable
        struct BackupArguments {
            @Guide(description: "Optional name for the backup.")
            var name: String?
        }

        private struct GetServerStatus: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "get_server_status"
            let description = MCVectorOnDeviceToolCatalog.definitions[0].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct ReadRecentLogs: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "read_recent_logs"
            let description = MCVectorOnDeviceToolCatalog.definitions[1].description
            typealias Arguments = LogArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(
                    name, arguments: MCVectorOnDeviceToolArguments.recentLogs(lines: arguments.lines), context: context,
                    host: host)
            }
        }

        private struct ListPlayers: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "list_players"
            let description = MCVectorOnDeviceToolCatalog.definitions[2].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct ListPlugins: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "list_plugins"
            let description = MCVectorOnDeviceToolCatalog.definitions[3].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct ListBackups: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "list_backups"
            let description = MCVectorOnDeviceToolCatalog.definitions[4].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct StartServer: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "start_server"
            let description = MCVectorOnDeviceToolCatalog.definitions[5].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct StopServer: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "stop_server"
            let description = MCVectorOnDeviceToolCatalog.definitions[6].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct RestartServer: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "restart_server"
            let description = MCVectorOnDeviceToolCatalog.definitions[7].description
            typealias Arguments = EmptyArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(name, arguments: .object([:]), context: context, host: host)
            }
        }

        private struct CreateBackup: Tool {
            let context: MCVectorToolContext
            let host: OnDeviceToolHost
            let name = "create_backup"
            let description = MCVectorOnDeviceToolCatalog.definitions[8].description
            typealias Arguments = BackupArguments
            func call(arguments: Arguments) async throws -> String {
                try await MCVectorOnDeviceTools.run(
                    name, arguments: MCVectorOnDeviceToolArguments.createBackup(name: arguments.name), context: context,
                    host: host)
            }
        }

        private static func run(
            _ name: String, arguments: MCPValue, context: MCVectorToolContext, host: OnDeviceToolHost
        ) async throws -> String {
            guard let definition = MCVectorOnDeviceToolCatalog.definition(named: name) else {
                return "Unknown tool: \(name)"
            }
            let jsonArguments = jsonValue(arguments)
            return try await host.run(name: name, arguments: jsonArguments, mutates: definition.mutates) {
                guard let handler = MCVectorTools.tools(context: context).first(where: { $0.name == name })?.handler
                else {
                    return "Unknown tool: \(name)"
                }
                let result = try await handler(arguments)
                return mcVectorOnDeviceToolText(result, toolName: name)
            }
        }
    }
#endif
