// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation
    import MCVectorAssistant

    @MainActor
    extension LiveToolsCheck {
        private typealias EffectDetails = (expected: String, found: String)

        static func effectDetail(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot, effect: String
        ) -> String {
            let details =
                configurationEffect(tool: tool, output: output, before: before, after: after)
                ?? settingsEffect(tool: tool, output: output, before: before, after: after)
                ?? playerAndBackupEffect(tool: tool, output: output, before: before, after: after)
                ?? pluginEffect(tool: tool, output: output, before: before, after: after)
                ?? serverEffect(tool: tool, output: output, before: before, after: after)
                ?? EffectDetails(
                    expected: "tool effect and returned values satisfy the scenario; effect result is \(effect)",
                    found: String(output.prefix(1500)))
            return "expected=\(details.expected); found=\(details.found); effect=\(effect)"
        }

        private static func configurationEffect(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot
        ) -> EffectDetails? {
            switch tool {
            case "get_server_properties":
                return (
                    "fixture server.properties values: \(before.properties ?? "missing")", String(output.prefix(1500))
                )
            case "update_server_properties":
                return ("disk motd changes to LiveTools", "after server.properties: \(after.properties ?? "missing")")
            case "read_config_file":
                return ("fixture config: \(before.config ?? "missing")", String(output.prefix(1500)))
            case "write_config_file":
                return ("config view-distance changes to 12", "after config: \(after.config ?? "missing")")
            case "list_files":
                return ("root listing includes server.properties", String(output.prefix(1500)))
            default:
                return nil
            }
        }

        private static func settingsEffect(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot
        ) -> EffectDetails? {
            switch tool {
            case "update_server_settings":
                return (
                    "server-1.memory=3072 MiB", "server-1.memory=\(after.fixture?.memory.description ?? "missing") MiB"
                )
            case "get_server_settings":
                let expected = [
                    "memoryMb=\(before.fixture?.memory.description ?? "missing")",
                    "port=\(before.fixture?.port.description ?? "missing")",
                ].joined(separator: ", ")
                return (expected, "memoryMb/port in output: \(String(output.prefix(1000)))")
            case "get_server_status":
                return ("runtime status=\(before.runtimeStatus ?? "missing")", String(output.prefix(1000)))
            case "read_recent_logs":
                return ("fixture console contains Starting minecraft server", String(output.prefix(1500)))
            default:
                return nil
            }
        }

        private static func playerAndBackupEffect(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot
        ) -> EffectDetails? {
            switch tool {
            case "list_players":
                return ("player lists=\(before.playerLists)", String(output.prefix(1500)))
            case "update_player_list":
                return ("whitelist contains LiveTester", "whitelist=\(after.playerLists["whitelist"] ?? [])")
            case "create_backup":
                return ("new backup named LiveToolsBackup.zip", "backups=\(after.backups.sorted())")
            case "list_backups":
                return ("backup named LiveToolsBackup.zip is present", String(output.prefix(1500)))
            case "restore_backup":
                return (
                    "eula.txt bytes return to fixture content",
                    "before=\(before.eula ?? "missing"), after=\(after.eula ?? "missing")"
                )
            default:
                return nil
            }
        }

        private static func pluginEffect(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot
        ) -> EffectDetails? {
            let beforeFiles = before.plugins.filter { $0.key.localizedCaseInsensitiveContains("LuckPerms") }.keys
                .sorted()
            let afterFiles = after.plugins.filter { $0.key.localizedCaseInsensitiveContains("LuckPerms") }.keys.sorted()
            switch tool {
            case "search_plugins":
                return ("LuckPerms project with a download count", String(output.prefix(1500)))
            case "list_plugin_versions":
                return ("a compatible version with a nonempty ID and name", String(output.prefix(1500)))
            case "list_plugins":
                return ("Essentials.jar appears in the installed plugins", String(output.prefix(1500)))
            case "update_plugins":
                return ("LuckPerms JAR bytes change", "before=\(beforeFiles), after=\(afterFiles)")
            case "toggle_plugin":
                return ("enabled LuckPerms jar becomes .jar.disabled", "LuckPerms files=\(afterFiles)")
            case "remove_plugin":
                return ("LuckPerms jar is absent after removal", "LuckPerms files=\(afterFiles)")
            default:
                return nil
            }
        }

        private static func serverEffect(
            tool: String, output: String, before: LiveToolVerifier.Snapshot,
            after: LiveToolVerifier.Snapshot
        ) -> EffectDetails? {
            switch tool {
            case "create_server":
                let jarIsZIP = after.created.flatMap { after.installedServers[$0.path]?.isZIP } ?? false
                return (
                    "LiveToolsServer registry entry and ZIP server.jar",
                    "server=\(after.created?.version ?? "missing"), jarZIP=\(jarIsZIP)"
                )
            case "clone_server", "delete_server":
                let directoryExists = after.clone.map { after.serverDirectories.contains($0.path) } ?? false
                return (
                    "LiveToolsClone registry and managed directory transition",
                    "registered=\(after.clone != nil), directory=\(directoryExists)"
                )
            case "upgrade_server":
                let jarIsZIP = after.fixture.flatMap { after.installedServers[$0.path]?.isZIP } ?? false
                return (
                    "a newer Paper version from the listed candidates and changed ZIP server.jar",
                    "version=\(after.fixture?.version ?? "missing"), jarZIP=\(jarIsZIP)"
                )
            case "list_server_versions":
                return (
                    "current \(before.fixture?.version ?? "missing") plus a newer candidate",
                    String(output.prefix(1500))
                )
            case "start_server", "stop_server", "restart_server", "send_command":
                let found = [
                    "before=\(before.runtimeStatus ?? "missing")",
                    "after=\(after.runtimeStatus ?? "missing")",
                    "console=\(after.console.values.suffix(8))",
                ].joined(separator: ", ")
                return ("runtime and console transition for \(tool)", found)
            case "create_file_entry", "rename_file", "move_files", "trash_files":
                return (
                    "expected file path and type transition for \(tool)",
                    "before=\(before.fileStates), after=\(after.fileStates)"
                )
            default:
                return nil
            }
        }
    }
#endif
