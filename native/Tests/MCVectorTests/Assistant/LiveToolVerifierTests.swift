// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation
    import MCVectorCore
    import Testing

    @testable import MCVector

    struct LiveToolVerifierTests {
        @Test func mutationsRequireRealFixtureTransitions() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            try fixture.write("motd=server-1\n", to: "servers/server-1/server.properties")
            try fixture.write("settings:\n  view-distance: 10\n", to: "servers/server-1/config/paper.yml")
            let before = fixture.snapshot()
            #expect(effect("get_server_properties", "motd=server-1", before, before) == .pass)
            #expect(effect("read_config_file", "settings:\n  view-distance: 10", before, before) == .pass)
            // What Claude's timeline shows: the structured result, the file as one JSON string.
            #expect(
                effect(
                    "read_config_file",
                    #"{"path":"config/paper.yml","truncated":false,"content":"settings:\n  view-distance: 10\n"}"#,
                    before, before) == .pass)
            #expect(effect("update_server_properties", "motd=LiveTools", before, before) != .pass)
            #expect(effect("write_config_file", "view-distance: 12", before, before) != .pass)
            try fixture.write("motd=LiveTools\n", to: "servers/server-1/server.properties")
            try fixture.write("settings:\n  view-distance: 12\n", to: "servers/server-1/config/paper.yml")
            let after = fixture.snapshot()
            #expect(effect("update_server_properties", "", before, after) == .pass)
            #expect(effect("write_config_file", "", before, after) == .pass)
            #expect(effect("update_server_properties", "", after, after) != .pass)
        }

        @Test func fileOperationsRequireTheExpectedPathAndType() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            let start = fixture.snapshot()
            let live = fixture.root.appending(path: "servers/server-1/live")
            try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)
            let withDirectory = fixture.snapshot()
            #expect(
                LiveToolVerifier.effect(
                    tool: "create_file_entry", stepID: "create-live-directory", output: "", before: start,
                    after: withDirectory) == .pass)
            #expect(effect("create_file_entry", "", start, withDirectory) != .pass)
            try fixture.write("", to: "servers/server-1/live/note.txt")
            let withNote = fixture.snapshot()
            #expect(effect("create_file_entry", "", withDirectory, withNote) == .pass)
            try FileManager.default.moveItem(at: live.appending(path: "note.txt"), to: live.appending(path: "memo.txt"))
            let renamed = fixture.snapshot()
            #expect(effect("rename_file", "", withNote, renamed) == .pass)
            let config = fixture.root.appending(path: "servers/server-1/config")
            try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
            try FileManager.default.copyItem(
                at: live.appending(path: "memo.txt"), to: config.appending(path: "memo.txt"))
            #expect(effect("move_files", "", renamed, fixture.snapshot()) != .pass)
            try FileManager.default.removeItem(at: live.appending(path: "memo.txt"))
            let moved = fixture.snapshot()
            #expect(effect("move_files", "", renamed, moved) == .pass)
            try FileManager.default.removeItem(at: config.appending(path: "memo.txt"))
            #expect(effect("trash_files", "", moved, fixture.snapshot()) == .pass)
            #expect(effect("trash_files", "", start, fixture.snapshot()) != .pass)
        }

        @Test func runtimeRequiresFreshConsoleEvidence() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            let startup = "Starting minecraft server version 1.21.10"
            let list = "There are 0 of a max of 20 players online:"
            let offline = fixture.snapshot(status: "offline")
            let online = fixture.snapshot(status: "online", console: [1: startup, 2: list])
            let restarted = fixture.snapshot(status: "online", console: [1: startup, 2: list, 3: startup])
            let newList = fixture.snapshot(status: "online", console: [3: startup, 4: list])
            #expect(effect("get_server_status", "The server is stopped.", offline, offline) == .pass)
            #expect(effect("start_server", "", offline, online) == .pass)
            #expect(effect("stop_server", "", online, offline) == .pass)
            #expect(effect("read_recent_logs", startup, online, online) == .pass)
            #expect(effect("restart_server", "", online, online) != .pass)
            #expect(effect("restart_server", "", online, restarted) == .pass)
            #expect(effect("send_command", list, online, online) != .pass)
            #expect(effect("send_command", "", restarted, newList) == .pass)
        }

        @Test func backupsAndRestoreObserveIndependentFiles() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            let eulaPath = "servers/server-1/eula.txt"
            let backupPath = "backups/server-1/LiveToolsBackup.zip"
            try fixture.write("eula=true\n", to: eulaPath)
            let before = fixture.snapshot()
            try fixture.write(
                #"{"serverId":"server-1","records":[{"archivePath":"LiveToolsBackup.zip","restoreEligible":true}]}"#,
                to: "backups/server-1/.mc-vector-backup-catalog.json")
            try fixture.write("not an archive", to: backupPath)
            #expect(effect("create_backup", "", before, fixture.snapshot()) != .pass)
            try fixture.writeZIP("backup", to: backupPath)
            let archived = fixture.snapshot()
            #expect(effect("create_backup", "", before, archived) == .pass)
            #expect(effect("list_backups", #"[{"name":"LiveToolsBackup.zip"}]"#, archived, archived) == .pass)
            #expect(effect("restore_backup", "", archived, archived) != .pass)
            try LiveToolVerifier.prepareRestore(in: fixture.root)
            let changed = fixture.snapshot()
            #expect(effect("restore_backup", "true", changed, changed) != .pass)
            try fixture.write("eula=true\n", to: eulaPath)
            #expect(effect("restore_backup", "", changed, fixture.snapshot()) == .pass)
        }

        @Test func checksPlayerListsAndInstalledPluginBytes() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            let baseline = fixture.snapshot()
            let lists = #"{"whitelist":[],"ops":[],"bannedPlayers":[],"bannedIps":[]}"#
            #expect(effect("list_players", lists, baseline, baseline) == .pass)
            #expect(effect("list_players", "[]", baseline, baseline) != .pass)
            try fixture.write(#"[{"name":"LiveTester","uuid":"sample-id"}]"#, to: "servers/server-1/whitelist.json")
            let oldJar = "servers/server-1/plugins/LuckPerms-Bukkit-5.5.1.jar"
            try fixture.writeZIP("version 1", to: oldJar)
            let installed = fixture.snapshot()
            #expect(effect("update_player_list", "", baseline, installed) == .pass)
            #expect(effect("install_plugin", "", baseline, installed) == .pass)
            #expect(effect("update_plugins", "Updated LuckPerms", installed, installed) != .pass)
            try fixture.writeZIP("version 2", to: oldJar)
            let updated = fixture.snapshot()
            #expect(effect("update_plugins", "", installed, updated) == .pass)
            let jar = fixture.root.appending(path: oldJar)
            let disabled = fixture.root.appending(path: oldJar + ".disabled")
            try FileManager.default.moveItem(at: jar, to: disabled)
            let toggled = fixture.snapshot()
            #expect(effect("toggle_plugin", "", updated, toggled) == .pass)
            try FileManager.default.removeItem(at: disabled)
            #expect(effect("remove_plugin", "", toggled, fixture.snapshot()) == .pass)
        }

        @Test func registryChangesNeedMatchingManagedArtifacts() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            try fixture.write("stand-in jar\n", to: "servers/server-1/server.jar")
            try fixture.registry([fixture.server(id: "server-1")])
            let original = fixture.snapshot()
            try fixture.registry([fixture.server(id: "server-1", memory: 3072)])
            let memoryUpdated = fixture.snapshot()
            let settingsOutput = #"{"result":{"memoryMb":2048,"port":25565}}"#
            #expect(effect("get_server_settings", settingsOutput, original, original) == .pass)
            #expect(effect("update_server_settings", "", original, memoryUpdated) == .pass)
            let clone = fixture.server(id: "clone-id", name: "LiveToolsClone")
            try fixture.registry([fixture.server(id: "server-1"), clone])
            #expect(effect("clone_server", "", original, fixture.snapshot()) != .pass)
            try fixture.write("stand-in jar\n", to: "servers/clone-id/server.jar")
            let cloned = fixture.snapshot()
            #expect(effect("clone_server", "", original, cloned) == .pass)
            try fixture.registry([fixture.server(id: "server-1")])
            #expect(effect("delete_server", "", cloned, fixture.snapshot()) != .pass)
            try FileManager.default.removeItem(at: fixture.root.appending(path: "servers/clone-id"))
            #expect(effect("delete_server", "", cloned, fixture.snapshot()) == .pass)
            let created = fixture.server(id: "created-id", name: "LiveToolsServer", port: 25631)
            try fixture.registry([fixture.server(id: "server-1"), created])
            #expect(effect("create_server", "", original, fixture.snapshot()) != .pass)
            try fixture.writeZIP("created jar", to: "servers/created-id/server.jar")
            #expect(effect("create_server", "", original, fixture.snapshot()) == .pass)
            try fixture.registry([fixture.server(id: "server-1", version: "26.1"), created])
            #expect(effect("upgrade_server", "", original, fixture.snapshot()) != .pass)
            try fixture.writeZIP("new jar", to: "servers/server-1/server.jar")
            #expect(
                LiveToolVerifier.effect(
                    tool: "upgrade_server", output: "", before: original, after: fixture.snapshot(),
                    availableVersions: ["26.1"]) == .pass)
            try fixture.registry([fixture.server(id: "server-1", version: "26.2"), created])
            #expect(
                LiveToolVerifier.effect(
                    tool: "upgrade_server", output: "", before: original, after: fixture.snapshot(),
                    availableVersions: ["26.1"]) != .pass)
        }

        @Test func structuredJSONToolOutputsAreVerifiedRecursively() throws {
            let fixture = try Fixture()
            defer { fixture.cleanUp() }
            try fixture.write("motd=server-1\n", to: "servers/server-1/server.properties")
            try fixture.registry([fixture.server(id: "server-1")])
            let baseline = fixture.snapshot()
            let properties = #"{"properties":{"server-port":"25565","motd":"server-1"}}"#
            #expect(effect("get_server_properties", properties, baseline, baseline) == .pass)
            let files = #"{"result":[{"name":"server.properties","isDirectory":false}]}"#
            #expect(effect("list_files", files, baseline, baseline) == .pass)
            let offline = fixture.snapshot(status: "offline")
            let status = #"{"result":{"running":false,"onlinePlayers":0}}"#
            #expect(effect("get_server_status", status, offline, offline) == .pass)
            let versions = #"{"result":{"currentVersion":"1.21.10","candidates":[{"version":"26.1"}]}}"#
            #expect(effect("list_server_versions", versions, baseline, baseline) == .pass)
            let startup = fixture.snapshot(status: "online", console: [1: "Starting minecraft server"])
            let logs = #"{"lines":["Starting minecraft server"],"count":1}"#
            #expect(effect("read_recent_logs", logs, startup, startup) == .pass)
        }

        private func effect(
            _ tool: String, _ output: String, _ before: LiveToolVerifier.Snapshot, _ after: LiveToolVerifier.Snapshot
        ) -> LiveToolVerifier.Effect {
            LiveToolVerifier.effect(tool: tool, output: output, before: before, after: after)
        }

        private struct Fixture {
            let root: URL

            init() throws {
                let native = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent().deletingLastPathComponent()
                root = native.appending(path: ".build/live-tool-verifier-tests/\(UUID().uuidString)")
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            }

            func cleanUp() { try? FileManager.default.removeItem(at: root) }

            func write(_ text: String, to relative: String) throws {
                try write(Data(text.utf8), to: relative)
            }

            func writeZIP(_ contents: String, to relative: String) throws {
                try write(Data([0x50, 0x4b, 0x03, 0x04]) + Data(contents.utf8), to: relative)
            }

            private func write(_ data: Data, to relative: String) throws {
                let url = root.appending(path: relative)
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url)
            }

            func server(
                id: String, name: String = "E2E Server", memory: Int = 2048, port: Int = 25565,
                version: String = "1.21.10"
            ) -> [String: Any] {
                [
                    "id": id, "name": name, "software": "Paper", "port": port, "memory": memory, "version": version,
                    "path": root.appending(path: "servers/\(id)").path,
                ]
            }

            func registry(_ servers: [[String: Any]]) throws {
                try write(JSONSerialization.data(withJSONObject: servers), to: "servers.json")
            }

            func snapshot(status: String? = nil, console: [Int: String] = [:]) -> LiveToolVerifier.Snapshot {
                let data = try? Data(contentsOf: root.appending(path: "servers.json"))
                let records = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] } ?? []
                let profiles = records.compactMap { record -> ServerProfile? in
                    guard let id = record["id"] as? String,
                        let name = record["name"] as? String,
                        let software = record["software"] as? String,
                        let version = record["version"] as? String,
                        let path = record["path"] as? String
                    else { return nil }
                    let memory = (record["memory"] as? Int).map { UInt64($0) }
                    let port = (record["port"] as? Int).map { Int64($0) }
                    return ServerProfile(
                        id: id, name: name, profileName: nil, groupName: nil, version: version, software: software,
                        port: port, memoryMb: memory, path: path, status: "stopped", javaPath: nil,
                        unavailableReason: nil, notifyOnHighCpu: false, notifyHighCpuThreshold: nil)
                }
                return LiveToolVerifier.snapshot(
                    dataDirectory: root, appServers: profiles, runtimeStatus: status, console: console)
            }
        }
    }
#endif
