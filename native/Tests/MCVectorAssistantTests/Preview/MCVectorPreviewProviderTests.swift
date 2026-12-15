// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import MCPKit
import MCVectorCore
import Testing

@testable import MCVectorAssistant

@MainActor
struct MCVectorPreviewProviderTests {
    private let localizer: MCVectorAssistantLocalizer = { key, arguments in
        MCVectorAssistantLocalization.substitute(
            key + "|" + arguments.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ","), [:]
        )
    }

    private func makeProvider(
        backend: FakeBackend = FakeBackend(), serverID: String? = "srv", control: (any ServerControl)? = nil,
        plugins: PluginRecordCache = PluginRecordCache()
    ) -> MCVectorPreviewProvider {
        MCVectorPreviewProvider(
            binding: ServerBinding(serverID: serverID, control: control), backend: backend, plugins: plugins,
            localizer: localizer
        )
    }

    @Test func propertyChangesShowTheFileBeforeAndAfter() async throws {
        let provider = makeProvider()
        let preview = await provider.preview(
            toolName: "mcp__mcvector__update_server_properties",
            arguments: .object([
                "changes": .object(["max-players": .string("30"), "difficulty": .string("hard")])
            ]))
        guard case .fileChange(let change)? = preview else {
            Issue.record("expected a file change")
            return
        }
        #expect(change.path == "server.properties")
        #expect(change.before == "#Minecraft server properties\nmax-players=20\nmotd=Hello\n")
        #expect(change.after == "#Minecraft server properties\nmax-players=30\nmotd=Hello\ndifficulty=hard\n")
        #expect(change.summary == "native.assistant.preview.updateProperties|changes=difficulty=hard, max-players=30")
    }

    @Test func configWritesShowTheCurrentTextOrAnEmptyFile() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.files["bukkit.yml"] = TextDocumentInfo(
                text: "a: 1\n", hasBom: false, lineEnding: .lf, mixedLineEndings: false)
        }
        let provider = makeProvider(backend: backend)
        guard
            case .fileChange(let existing)? = await provider.preview(
                toolName: "write_config_file",
                arguments: .object(["path": .string("bukkit.yml"), "content": .string("a: 2\n")])
            )
        else {
            Issue.record("expected a file change")
            return
        }
        #expect(existing.before == "a: 1\n")
        #expect(existing.after == "a: 2\n")
        guard
            case .fileChange(let created)? = await provider.preview(
                toolName: "write_config_file",
                arguments: .object(["path": .string("new.yml"), "content": .string("x")])
            )
        else {
            Issue.record("expected a file change")
            return
        }
        #expect(created.before == "")
        #expect(created.summary == "native.assistant.preview.writeFile|path=new.yml")
    }

    @Test func callsThatCannotBePreviewedGiveNoPreview() async {
        let provider = makeProvider()
        #expect(
            await provider.preview(
                toolName: "write_config_file", arguments: .object(["path": .string("../x"), "content": .string("")]))
                == nil)
        #expect(await provider.preview(toolName: "update_server_properties", arguments: .object([:])) == nil)
        #expect(await provider.preview(toolName: "get_server_properties", arguments: .object([:])) == nil)
        #expect(await provider.preview(toolName: "start_server", arguments: .object([:])) == nil)
        #expect(
            await makeProvider(serverID: nil).preview(
                toolName: "update_server_properties", arguments: .object(["changes": .object(["a": .string("1")])])
            ) == nil)
    }

    @Test func serverControlPreviewsCarryTheOnlinePlayers() async {
        let control = FakeServerControl()
        control.onlinePlayers = 4
        let provider = makeProvider(control: control)
        for action in ["start", "stop", "restart"] {
            let preview = await provider.preview(toolName: "mcp__mcvector__\(action)_server", arguments: .object([:]))
            #expect(preview == .serverControl(PreviewServerControl(action: action, onlinePlayers: 4)))
        }
        control.onlinePlayers = nil
        #expect(
            await provider.preview(toolName: "stop_server", arguments: .object([:]))
                == .serverControl(PreviewServerControl(action: "stop", onlinePlayers: 0)))
    }

    @Test func commandsArePreviewedAsSent() async {
        let provider = makeProvider()
        #expect(
            await provider.preview(toolName: "send_command", arguments: .object(["command": .string(" /say hi ")]))
                == .command("say hi"))
        #expect(await provider.preview(toolName: "send_command", arguments: .object(["command": .string("")])) == nil)
    }

    @Test func installPreviewsUseVersionMetadataAndTheSearchRecordWithoutPreparing() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.versions = [
                PluginVersionRecord(
                    id: "v14", name: "1.4", gameVersions: ["1.21.4"], loaders: ["paper"], published: "2026-12-01")
            ]
        }
        let cache = PluginRecordCache()
        await cache.store(pluginRecord(project: .modrinth(projectId: "abc"), name: "HomesPlus", downloads: 5000))
        let provider = makeProvider(backend: backend, plugins: cache)
        guard
            case .plugin(let plugin)? = await provider.preview(
                toolName: "install_plugin", arguments: .object(["id": .string("modrinth:abc")]))
        else {
            Issue.record("expected a plugin preview")
            return
        }
        #expect(plugin.action == "install")
        #expect(plugin.name == "HomesPlus")
        #expect(plugin.version == "1.4")
        #expect(plugin.source == "Modrinth")
        #expect(plugin.destination == "plugins")
        #expect(plugin.downloads == 5000)
        #expect(plugin.iconURL == "https://example.test/icon.png")
        #expect(plugin.projectURL == "https://example.test/HomesPlus")
        #expect(plugin.gameVersions == ["1.21.4"])
        #expect(plugin.dependencies.isEmpty)
        #expect(plugin.selectedVersionID == "v14")
        #expect(
            plugin.versions == [
                PreviewPluginVersion(
                    id: "v14", name: "1.4", gameVersions: ["1.21.4"], loaders: ["paper"],
                    published: "2026-12-01", compatible: true
                )
            ])
        #expect(plugin.offersBackupFirst)
        #expect(plugin.danger)
        // Previewing only reads metadata; it never creates a pending install plan.
        #expect(backend.withState { $0.preparedVersionIDs.isEmpty && $0.executed.isEmpty })
    }

    @Test func installPreviewWithoutASearchRecordStillUsesMetadataAndDoesNotPrepare() async {
        let backend = FakeBackend()
        backend.withState {
            $0.versions = [
                PluginVersionRecord(
                    id: "v14", name: "1.4", gameVersions: ["1.21.4"], loaders: ["paper"], published: nil)
            ]
            $0.failingProjectLookups.insert("modrinth:abc")
        }
        let provider = makeProvider(backend: backend)
        guard
            case .plugin(let plugin)? = await provider.preview(
                toolName: "install_plugin", arguments: .object(["id": .string("modrinth:abc")]))
        else {
            Issue.record("expected a plugin preview")
            return
        }
        #expect(plugin.name == "1.4")
        #expect(plugin.iconURL == "")
        #expect(plugin.description == "")
        #expect(backend.withState { $0.projectLookups == ["modrinth:abc"] })
        #expect(backend.withState { $0.preparedVersionIDs.isEmpty })
    }

    @Test func removePreviewNamesTheInstalledFile() async {
        let backend = FakeBackend()
        backend.withState {
            $0.installed = [
                InstalledPlugin(
                    fileName: "Essentials-2.21.jar", enabled: true,
                    origin: PluginOrigin(project: .hangar(owner: "o", slug: "s"), version: "2.21"), update: .unknown),
                InstalledPlugin(fileName: "Mine.jar.disabled", enabled: false, origin: nil, update: .local),
            ]
        }
        let provider = makeProvider(backend: backend)
        guard
            case .plugin(let known)? = await provider.preview(
                toolName: "remove_plugin", arguments: .object(["file_name": .string("Essentials-2.21.jar")]))
        else {
            Issue.record("expected a plugin preview")
            return
        }
        #expect(known.action == "remove")
        #expect(known.name == "Essentials-2.21")
        #expect(known.version == "2.21")
        #expect(known.source == "Hangar")
        #expect(known.destination == "plugins/Essentials-2.21.jar")
        guard
            case .plugin(let local)? = await provider.preview(
                toolName: "remove_plugin", arguments: .object(["file_name": .string("Mine.jar.disabled")]))
        else {
            Issue.record("expected a plugin preview")
            return
        }
        #expect(local.name == "Mine")
        #expect(local.source == "native.assistant.preview.localPlugin|")
        #expect(
            await provider.preview(toolName: "remove_plugin", arguments: .object(["file_name": .string("Other.jar")]))
                == nil)
    }

    @Test func serverCreationPreviewShowsTheValuesThatWillBeUsed() async {
        let provider = makeProvider(serverID: nil)
        let preview = await provider.preview(
            toolName: "create_server",
            arguments: .object([
                "name": .string("play"), "software": .string("paper"), "version": .string("1.21.4"),
                "memory_mb": .int(1500),
            ]))
        #expect(
            preview
                == .serverCreation(
                    PreviewServerCreation(
                        name: "play", software: "Paper", version: "1.21.4", memoryMB: 2048, port: 25565)))
        #expect(
            await provider.preview(
                toolName: "create_server",
                arguments: .object(["name": .string("a b"), "software": .string("Paper"), "version": .string("1")]))
                == nil)
    }
}

extension MCVectorPreviewProviderTests {
    @Test func settingsPreviewShowsPersistedValuesAndRequestedChanges() async {
        let backend = FakeBackend()
        backend.withState {
            $0.managementResults["get_server_settings"] = .object([
                "memoryMb": .int(2048), "autoRestartOnCrash": .bool(false),
            ])
        }
        guard
            case .changes(let preview)? = await makeProvider(backend: backend).preview(
                toolName: "update_server_settings",
                arguments: .object([
                    "changes": .object(["memory_mb": .int(4096), "auto_restart_on_crash": .bool(true)])
                ])
            )
        else {
            Issue.record("Expected settings changes")
            return
        }
        #expect(preview.rows.first { $0.label == "memory_mb" }?.before == "2048")
        #expect(preview.rows.first { $0.label == "memory_mb" }?.after == "4096")
        #expect(preview.rows.first { $0.label == "auto_restart_on_crash" }?.before == "false")
        #expect(!preview.danger)
    }

    @Test func trashPreviewListsFilesAndTotalsBytes() async {
        let backend = FakeBackend()
        backend.withState {
            $0.managementResults["list_files"] = .array([
                .object(["name": .string("notes.txt"), "isDirectory": .bool(false), "size": .int(24)])
            ])
        }
        guard
            case .files(let preview)? = await makeProvider(backend: backend).preview(
                toolName: "trash_files",
                arguments: .object(["entries": .array([.string("notes.txt")])])
            )
        else {
            Issue.record("Expected file preview")
            return
        }
        #expect(preview.entries == [PreviewFileEntry(path: "notes.txt", isDirectory: false, bytes: 24)])
        #expect(preview.totalBytes == 24)
        #expect(preview.danger)
    }

    @Test func upgradePreviewShowsThePreparedVersionAndRequiredJava() async {
        let backend = FakeBackend()
        backend.withState {
            $0.managementResults["prepare_server_upgrade"] = .object([
                "software": .string("Purpur"), "targetVersion": .string("1.21.5"),
                "requiredJava": .object(["major": .int(21)]),
                "downgrade": .bool(false), "serverRunning": .bool(true), "verified": .bool(true),
            ])
        }
        guard
            case .versionChange(let preview)? = await makeProvider(backend: backend).preview(
                toolName: "upgrade_server",
                arguments: .object(["software": .string("Purpur"), "version": .string("1.21.5")])
            )
        else {
            Issue.record("Expected version change")
            return
        }
        #expect(preview.softwareBefore == "Paper")
        #expect(preview.softwareAfter == "Purpur")
        #expect(preview.versionBefore == "1.21.4")
        #expect(preview.versionAfter == "1.21.5")
        #expect(preview.requiredJava == "Java 21")
        #expect(preview.warnings.count == 1)
        #expect(preview.offersBackupFirst && preview.danger)
    }

    @Test func playerRenameCloneAndRestorePreviewsShowChanges() async {
        let backend = FakeBackend()
        backend.withState {
            $0.managementResults["list_players"] = .object(["whitelist": .array([.object(["name": .string("Alex")])])])
        }
        let provider = makeProvider(backend: backend)
        guard
            case .changes(let players)? = await provider.preview(
                toolName: "update_player_list",
                arguments: .object(["list": .string("whitelist"), "action": .string("add"), "value": .string("Steve")])
            )
        else {
            Issue.record("Expected player changes")
            return
        }
        #expect(players.rows.first?.before == "Alex")
        #expect(players.rows.first?.after == "Alex, Steve")
        guard
            case .changes(let rename)? = await provider.preview(
                toolName: "rename_file",
                arguments: .object(["path": .string("config/a.yml"), "new_name": .string("b.yml")])
            )
        else {
            Issue.record("Expected rename changes")
            return
        }
        #expect(rename.rows.first?.after == "config/b.yml")
        guard
            case .changes(let clone)? = await provider.preview(
                toolName: "clone_server", arguments: .object(["name": .string("copy")]))
        else {
            Issue.record("Expected clone changes")
            return
        }
        #expect(clone.rows.first?.before == "Survival")
        #expect(clone.rows.first?.after == "copy")
        guard
            case .changes(let restore)? = await provider.preview(
                toolName: "restore_backup",
                arguments: .object(["name": .string("safe.zip")])
            )
        else {
            Issue.record("Expected restore changes")
            return
        }
        #expect(restore.offersBackupFirst && restore.danger)
    }
}

extension MCVectorPreviewProviderTests {
    @Test func backupPreviewShowsLocalizedEstimateAndStopEffect() async {
        let backend = FakeBackend()
        backend.withState {
            $0.profile.status = "running"
            $0.managementResults["estimate_backup_duration"] = .object([
                "durationMs": .int(1501), "sizeBytes": .int(100),
            ])
        }
        guard
            case .changes(let preview)? = await makeProvider(backend: backend).preview(
                toolName: "create_backup", arguments: .object([:]))
        else {
            Issue.record("Expected backup changes")
            return
        }
        #expect(preview.rows.first?.after == "native.assistant.preview.backupDuration|seconds=2")
        #expect(preview.rows.last?.label == "native.assistant.preview.status|")
        #expect(preview.rows.last?.before == "native.assistant.preview.running|")
        #expect(preview.rows.last?.after == "native.assistant.preview.stopped|")
        #expect(!preview.danger)
    }
}
