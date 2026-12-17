// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import CryptoKit
    import Foundation
    import MCVectorCore

    enum LiveToolVerifier {
        enum Effect: Equatable, CustomStringConvertible {
            case pass
            case fail(String)
            case notApplicable

            var description: String {
                switch self {
                case .pass: "pass"
                case .fail(let reason): "fail(\(reason))"
                case .notApplicable: "notApplicable"
                }
            }
        }

        struct Server {
            let id: String
            let name: String
            let software: String
            let version: String
            let memory: Int
            let port: Int
            let path: String
        }

        struct Artifact: Equatable {
            let hash: SHA256.Digest
            let isZIP: Bool
        }

        struct Snapshot {
            let registry: [Server]?
            let installedServers: [String: Artifact]
            let serverDirectories: Set<String>
            let properties: String?
            let config: String?
            let eula: String?
            let fileStates: [String: FileAttributeType]
            let playerLists: [String: [String]]
            let plugins: [String: Artifact]
            let backups: Set<String>
            let runtimeStatus: String?
            let console: [Int: String]

            var fixture: Server? { registry?.first { $0.id == "server-1" } }
            var created: Server? { registry?.first { $0.name == "LiveToolsServer" } }
            var clone: Server? { registry?.first { $0.name == "LiveToolsClone" } }
        }

        static let playerListFiles = [
            "whitelist": "whitelist.json", "ops": "ops.json",
            "bannedPlayers": "banned-players.json", "bannedIps": "banned-ips.json",
        ]
        static let restoreMarker = "# LIVE-tools restore probe\n"
        static let fixtureEula = "eula=true\n"
        static let startupMessage = "Starting minecraft server"
        static let listMessage = "There are 0 of a max of 20 players online:"
        static let backupName = "LiveToolsBackup.zip"

        static func prepareRestore(in dataDirectory: URL) throws {
            guard backupArchives(in: dataDirectory).contains(backupName) else {
                throw CocoaError(.fileReadNoSuchFile)
            }
            let eula = dataDirectory.appending(path: "servers/server-1/eula.txt")
            guard try String(contentsOf: eula, encoding: .utf8) == fixtureEula else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try (fixtureEula + restoreMarker).write(to: eula, atomically: true, encoding: .utf8)
        }

        static func snapshot(
            dataDirectory: URL, appServers: [ServerProfile]? = nil, runtimeStatus: String? = nil,
            console: [Int: String] = [:]
        ) -> Snapshot {
            let servers = dataDirectory.appending(path: "servers", directoryHint: .isDirectory)
            let server = servers.appending(path: "server-1", directoryHint: .isDirectory)
            let registry = appServers.map { servers in
                servers.map {
                    Server(
                        id: $0.id, name: $0.name, software: $0.software, version: $0.version,
                        memory: Int($0.memoryMb ?? 0), port: Int($0.port ?? 0), path: $0.path)
                }
            }
            let serverDirectories = children(servers).filter { fileType($0) == .typeDirectory }
            let installedServers = Dictionary(
                uniqueKeysWithValues: serverDirectories.compactMap { folder in
                    fingerprint(folder.appending(path: "server.jar")).map { (folder.path, $0) }
                })
            let fileStates = Dictionary(
                uniqueKeysWithValues: ["live", "live/note.txt", "live/memo.txt", "config/memo.txt"].compactMap { path in
                    fileType(server.appending(path: path)).map { (path, $0) }
                })
            let players = playerListFiles.mapValues { file in
                jsonArray(text(server.appending(path: file)) ?? "").compactMap {
                    ($0["name"] ?? $0["ip"]) as? String
                }
            }
            let plugins = Dictionary(
                uniqueKeysWithValues: children(server.appending(path: "plugins")).compactMap { file in
                    let name = file.lastPathComponent
                    let extensionCheck = name.lowercased()
                    guard extensionCheck.hasSuffix(".jar") || extensionCheck.hasSuffix(".jar.disabled") else {
                        return nil as (String, Artifact)?
                    }
                    return fingerprint(file).map { (name, $0) }
                })
            return Snapshot(
                registry: registry, installedServers: installedServers,
                serverDirectories: Set(serverDirectories.map(\.path)),
                properties: text(server.appending(path: "server.properties")),
                config: text(server.appending(path: "config/paper.yml")),
                eula: text(server.appending(path: "eula.txt")),
                fileStates: fileStates, playerLists: players, plugins: plugins,
                backups: backupArchives(in: dataDirectory), runtimeStatus: runtimeStatus, console: console
            )
        }
        struct EffectContext {
            let stepID: String?
            let output: String
            let before: Snapshot
            let after: Snapshot
            let availableVersions: Set<String>
        }

        private enum ToolGroup {
            case settings, files, runtime, players, backups, plugins, serverManagement
        }

        private static let toolGroups: [String: ToolGroup] = [
            "get_server_properties": .settings,
            "update_server_properties": .settings,
            "read_config_file": .settings,
            "write_config_file": .settings,
            "get_server_settings": .settings,
            "update_server_settings": .settings,
            "list_files": .files,
            "create_file_entry": .files,
            "rename_file": .files,
            "move_files": .files,
            "trash_files": .files,
            "get_server_status": .runtime,
            "start_server": .runtime,
            "stop_server": .runtime,
            "restart_server": .runtime,
            "send_command": .runtime,
            "read_recent_logs": .runtime,
            "list_players": .players,
            "update_player_list": .players,
            "create_backup": .backups,
            "list_backups": .backups,
            "restore_backup": .backups,
            "search_plugins": .plugins,
            "list_plugin_versions": .plugins,
            "install_plugin": .plugins,
            "list_plugins": .plugins,
            "update_plugins": .plugins,
            "toggle_plugin": .plugins,
            "remove_plugin": .plugins,
            "list_server_versions": .serverManagement,
            "create_server": .serverManagement,
            "clone_server": .serverManagement,
            "delete_server": .serverManagement,
            "upgrade_server": .serverManagement,
        ]

        static func effect(
            tool: String, stepID: String? = nil, output: String, before: Snapshot, after: Snapshot,
            availableVersions: Set<String> = []
        ) -> Effect {
            let context = EffectContext(
                stepID: stepID, output: output, before: before, after: after, availableVersions: availableVersions)
            return switch toolGroups[tool] {
            case .settings: settingsEffect(tool: tool, context: context)
            case .files: filesEffect(tool: tool, context: context)
            case .runtime: runtimeEffect(tool: tool, context: context)
            case .players: playersEffect(tool: tool, context: context)
            case .backups: backupsEffect(tool: tool, context: context)
            case .plugins: pluginsEffect(tool: tool, context: context)
            case .serverManagement: serverManagementEffect(tool: tool, context: context)
            case nil: .notApplicable
            }
        }
    }
#endif
