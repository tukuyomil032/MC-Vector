// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore
import Synchronization
import Testing

@testable import MCVectorAssistant

@MainActor
struct MCVectorToolsTests {
    func makeContext(
        backend: FakeBackend = FakeBackend(), serverID: String? = "srv", control: (any ServerControl)? = nil,
        plugins: PluginRecordCache = PluginRecordCache(),
        localizer: @escaping MCVectorAssistantLocalizer = MCVectorAssistantLocalization.bundleLocalizer,
        onCreated: @escaping @Sendable (CreatedServerInfo) async -> Void = { _ in }
    ) -> MCVectorToolContext {
        MCVectorToolContext(
            binding: ServerBinding(serverID: serverID, control: control), backend: backend,
            plugins: plugins, localizer: localizer, onServerCreated: onCreated
        )
    }

    @Test func aBoundConversationOffersEveryToolExceptCreateServer() {
        let names = MCVectorTools.tools(context: makeContext()).map(\.name)
        #expect(names == MCVectorTools.toolNames.filter { $0 != "create_server" })
        #expect(MCVectorTools.tools(context: makeContext(serverID: nil)).map(\.name) == MCVectorTools.toolNames)
    }

    @Test func managementToolsHaveSpecificDescriptionsAndSettingsKeys() {
        let tools = Dictionary(
            uniqueKeysWithValues: MCVectorTools.tools(context: makeContext()).map { ($0.name, $0) })
        #expect(
            tools["list_players"]?.description
                == "List the server's whitelist, operators, banned players and banned IPs.")
        #expect(tools["list_files"]?.description.contains("empty path selects its root") == true)
        let settings = tools["update_server_settings"]?.description ?? ""
        for key in ["memory_mb", "auto_restart_on_crash", "auto_backup_enabled", "notify_high_cpu_threshold"] {
            #expect(settings.contains(key), "missing setting key: \(key)")
        }
        #expect(settings.contains("upgrade_server"))
        let generatedFallback = MCVectorTools.managementNames.contains { name in
            tools[name]?.description == "\(name.replacingOccurrences(of: "_", with: " ")). "
                + "Operates only on the conversation's server."
        }
        #expect(!generatedFallback)
    }

    @Test func everyToolHasAnObjectSchemaAndTheReadOnlyHintsMatchTheDefaultPermissions() {
        for tool in MCVectorTools.tools(context: makeContext(serverID: nil)) {
            #expect(tool.inputSchema["type"]?.stringValue == "object", "\(tool.name)")
            #expect(!tool.description.isEmpty)
        }
        let readOnly = Set(
            MCVectorTools.tools(context: makeContext()).filter { $0.annotations?.readOnlyHint == true }.map(\.name))
        #expect(
            readOnly == [
                "get_server_properties", "read_config_file", "search_plugins", "list_plugins", "read_recent_logs",
                "get_server_status",
                "list_players", "list_backups", "get_server_settings", "list_server_versions", "list_plugin_versions",
                "list_files",
            ])
    }

    /// The server ids `onFilesChanged` was called with while `name` ran.
    private func fileChanges(_ name: String, _ arguments: [String: MCPValue], backend: FakeBackend = FakeBackend())
        async throws -> [String]
    {
        let changed = Mutex<[String]>([])
        let context = MCVectorToolContext(
            binding: ServerBinding(serverID: "srv", control: nil), backend: backend, plugins: PluginRecordCache(),
            onFilesChanged: { id in changed.withLock { $0.append(id) } }, onServerCreated: { _ in })
        _ = try await call(MCVectorTools.tools(context: context), name, .object(arguments))
        return changed.withLock { $0 }
    }

    @Test func aToolThatCanChangeFilesTellsTheApp() async throws {
        #expect(
            try await fileChanges("write_config_file", ["path": .string("ops.yml"), "content": .string("a: 1")]) == [
                "srv"
            ])
        #expect(
            try await fileChanges(
                "create_file_entry", ["parent": .string(""), "name": .string("notes"), "directory": .bool(true)]) == [
                    "srv"
                ])
        #expect(try await fileChanges("restore_backup", ["name": .string("backup.zip")]) == ["srv"])
    }

    /// Moving several files can stop halfway, with some of them moved.
    @Test func aFailedChangeTellsTheAppToo() async throws {
        let backend = FakeBackend()
        backend.withState { $0.managementFailures = ["move_files"] }
        #expect(
            try await fileChanges(
                "move_files", ["entries": .array([.string("a")]), "destination": .string("b")], backend: backend) == [
                    "srv"
                ])
    }

    /// Nothing is left to list after a deletion.
    @Test func readingAndDeletingTheServerTellNothing() async throws {
        #expect(try await fileChanges("get_server_properties", [:]).isEmpty)
        #expect(try await fileChanges("list_files", [:]).isEmpty)
        #expect(try await fileChanges("delete_server", [:]).isEmpty)
    }

    @Test func getServerPropertiesReturnsTextAndStructuredContent() async throws {
        let tools = MCVectorTools.tools(context: makeContext())
        let result = try await call(tools, "get_server_properties")
        #expect(!result.isError)
        #expect(result.text.contains("max-players=20"))
        #expect(result.structuredContent?["properties"]?["motd"]?.stringValue == "Hello")
    }

    @Test func updateServerPropertiesSendsSortedUpdatesAndReportsAPortChange() async throws {
        let backend = FakeBackend()
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let result = try await call(
            tools, "update_server_properties",
            .object([
                "changes": .object([
                    "server-port": .string("25570"), "max-players": .int(30),
                ])
            ]))
        #expect(!result.isError)
        #expect(
            backend.withState { $0.savedUpdates } == [
                PropertyUpdate(key: "max-players", value: "30"), PropertyUpdate(key: "server-port", value: "25570"),
            ])
        #expect(result.text.contains("Restart the server"))
        #expect(result.structuredContent?["port"]?.intValue == 25570)
        #expect(result.structuredContent?["restartRequired"]?.boolValue == true)
    }

    @Test func badArgumentsComeBackAsToolErrors() async throws {
        let tools = MCVectorTools.tools(context: makeContext())
        #expect(
            try await call(tools, "update_server_properties", .object(["changes": .object(["a b": .string("1")])]))
                .isError)
        #expect(try await call(tools, "update_server_properties", .object([:])).isError)
        #expect(try await call(tools, "read_config_file", .object(["path": .string("../etc/passwd")])).isError)
        #expect(
            try await call(tools, "write_config_file", .object(["path": .string("start.sh"), "content": .string("x")]))
                .isError)
        #expect(try await call(tools, "read_recent_logs", .object(["lines": .int(0)])).isError)
    }

    @Test func coreFailuresUseTheCodeThenUnknownThenCoreEnglishAndKeepOtherErrors() async throws {
        let localizer: MCVectorAssistantLocalizer = { key, _ in
            switch key {
            case "error.server.not_found": "Localized server error"
            case "error.unknown": "Localized generic error"
            default: key
            }
        }

        let knownBackend = FakeBackend()
        knownBackend.withState { $0.serverPropertiesFailure = ("server.not_found", "Core English message") }
        let known = try await call(
            MCVectorTools.tools(context: makeContext(backend: knownBackend, localizer: localizer)),
            "get_server_properties")
        #expect(known.isError)
        #expect(known.text == "Localized server error")

        let unknownBackend = FakeBackend()
        unknownBackend.withState { $0.serverPropertiesFailure = ("custom.unknown_code", "Core English message") }
        let unknown = try await call(
            MCVectorTools.tools(context: makeContext(backend: unknownBackend, localizer: localizer)),
            "get_server_properties")
        #expect(unknown.isError)
        #expect(unknown.text == "Localized generic error")

        let fallbackBackend = FakeBackend()
        fallbackBackend.withState { $0.serverPropertiesFailure = ("custom.unknown_code", "Core English message") }
        let fallback = try await call(
            MCVectorTools.tools(context: makeContext(backend: fallbackBackend, localizer: { key, _ in key })),
            "get_server_properties")
        #expect(fallback.isError)
        #expect(fallback.text == "Core English message")

        let nonCore = try await call(
            MCVectorTools.tools(context: makeContext(localizer: localizer)),
            "read_config_file", .object(["path": .string("missing.yml")]))
        #expect(nonCore.isError)
        #expect(nonCore.text == "missing file")
    }

    @Test func missingConfigFileUsesLocalizedPathSpecificToolError() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.readTextFailure = (
                "server.operation_failed",
                "Failed to read file: No such file or directory (os error 2)"
            )
        }
        let localizer: MCVectorAssistantLocalizer = { key, arguments in
            key == "error.files.not_found" ? "No file at \(arguments["path"] ?? "?")." : key
        }
        let result = try await call(
            MCVectorTools.tools(context: makeContext(backend: backend, localizer: localizer)),
            "read_config_file", .object(["path": .string("whitelist.json")]))
        #expect(result.isError)
        #expect(result.text == "No file at whitelist.json.")
    }

    @Test func readConfigFileReturnsTheFileAndTruncatesHugeOnes() async throws {
        let backend = FakeBackend()
        let big = String(repeating: "a", count: 100_500)
        backend.withState {
            $0.files["bukkit.yml"] = TextDocumentInfo(
                text: "x: 1\n", hasBom: false, lineEnding: .lf, mixedLineEndings: false)
            $0.files["huge.yml"] = TextDocumentInfo(text: big, hasBom: false, lineEnding: .lf, mixedLineEndings: false)
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let small = try await call(tools, "read_config_file", .object(["path": .string("bukkit.yml")]))
        #expect(small.text == "x: 1\n")
        #expect(small.structuredContent?["content"]?.stringValue == "x: 1\n")
        #expect(small.structuredContent?["path"]?.stringValue == "bukkit.yml")
        #expect(small.structuredContent?["truncated"]?.boolValue == false)
        let large = try await call(tools, "read_config_file", .object(["path": .string("huge.yml")]))
        #expect(large.structuredContent?["truncated"]?.boolValue == true)
        #expect(large.structuredContent?["content"]?.stringValue?.count == 100_000)
        #expect(large.text.hasSuffix("[truncated after 100000 characters]"))
        #expect(try await call(tools, "read_config_file", .object(["path": .string("missing.yml")])).isError)
    }

    @Test func writeConfigFileKeepsTheExistingFilesLineEndingAndBom() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.files["a.yml"] = TextDocumentInfo(text: "old", hasBom: true, lineEnding: .crlf, mixedLineEndings: true)
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let updated = try await call(
            tools, "write_config_file", .object(["path": .string("a.yml"), "content": .string("new\n")]))
        #expect(!updated.isError)
        #expect(updated.structuredContent?["created"]?.boolValue == false)
        let written = backend.withState { $0.files["a.yml"] }
        #expect(written == TextDocumentInfo(text: "new\n", hasBom: true, lineEnding: .crlf, mixedLineEndings: false))

        let created = try await call(
            tools, "write_config_file", .object(["path": .string("plugins/X/c.yml"), "content": .string("k: v")]))
        #expect(created.structuredContent?["created"]?.boolValue == true)
        #expect(backend.withState { $0.files["plugins/X/c.yml"]?.lineEnding } == .lf)
    }

    @Test func serverControlToolsUseTheAppsControl() async throws {
        let control = FakeServerControl()
        let tools = MCVectorTools.tools(context: makeContext(control: control))
        let started = try await call(tools, "start_server")
        #expect(started.structuredContent?["running"]?.boolValue == true)
        #expect(started.structuredContent?["onlinePlayers"]?.intValue == 3)
        let again = try await call(tools, "start_server")
        #expect(again.text == "The server is already running.")
        _ = try await call(tools, "restart_server")
        _ = try await call(tools, "stop_server")
        let idle = try await call(tools, "stop_server")
        #expect(idle.text == "The server is not running.")
        #expect(control.calls == ["start", "restart", "stop"])
    }

    @Test func serverStatusTellsWhetherTheServerRunsWithoutStartingIt() async throws {
        let control = FakeServerControl()
        let tools = MCVectorTools.tools(context: makeContext(control: control))
        let stopped = try await call(tools, "get_server_status")
        #expect(stopped.text == "The server is stopped.")
        #expect(stopped.structuredContent?["running"]?.boolValue == false)
        control.isRunning = true
        let running = try await call(tools, "get_server_status")
        #expect(running.text == "The server is running.")
        #expect(running.structuredContent?["running"]?.boolValue == true)
        #expect(running.structuredContent?["onlinePlayers"]?.intValue == 3)
        #expect(control.calls.isEmpty)
    }

    @Test func serverToolsFailClearlyWithoutAServerOrControl() async throws {
        let noControl = MCVectorTools.tools(context: makeContext(control: nil))
        #expect(try await call(noControl, "start_server").isError)
        #expect(try await call(noControl, "get_server_status").isError)
        #expect(try await call(noControl, "read_recent_logs").isError)
        let unbound = MCVectorTools.tools(context: makeContext(serverID: nil, control: FakeServerControl()))
        let result = try await call(unbound, "get_server_properties")
        #expect(result.isError)
        #expect(result.text.contains("create_server"))
    }

    @Test func sendCommandNormalizesAndNeedsARunningServer() async throws {
        let backend = FakeBackend()
        let control = FakeServerControl()
        let tools = MCVectorTools.tools(context: makeContext(backend: backend, control: control))
        #expect(try await call(tools, "send_command", .object(["command": .string("say hi")])).isError)
        control.isRunning = true
        let result = try await call(tools, "send_command", .object(["command": .string("  /say hi  ")]))
        #expect(!result.isError)
        #expect(backend.withState { $0.sentCommands } == ["say hi"])
        #expect(try await call(tools, "send_command", .object(["command": .string("say a\nstop")])).isError)
        #expect(try await call(tools, "send_command", .object(["command": .string("/")])).isError)
    }

    @Test func readRecentLogsDefaultsToOneHundredLines() async throws {
        let control = FakeServerControl()
        control.lines = (1...150).map { "line \($0)" }
        let tools = MCVectorTools.tools(context: makeContext(control: control))
        let result = try await call(tools, "read_recent_logs")
        #expect(result.structuredContent?["count"]?.intValue == 100)
        #expect(result.structuredContent?["lines"]?.arrayValue?.count == 100)
        #expect(result.structuredContent?["lines"]?[0]?.stringValue == "line 51")
        #expect(result.text.hasSuffix("line 150"))
        let few = try await call(tools, "read_recent_logs", .object(["lines": .int(2)]))
        #expect(few.text == "line 149\nline 150")
        #expect(few.structuredContent?["lines"]?.arrayValue?.compactMap(\.stringValue) == ["line 149", "line 150"])
    }

    @Test func createServerValidatesRoundsMemoryUpAndNotifiesTheHost() async throws {
        let backend = FakeBackend()
        let created = CreatedBox()
        let tools = MCVectorTools.tools(
            context: makeContext(
                backend: backend, serverID: nil, onCreated: { info in created.id = info.server.id }))
        let result = try await call(
            tools, "create_server",
            .object([
                "name": .string("my-server"), "software": .string("paper"), "version": .string("1.21.4"),
                "memory_mb": .int(3000), "port": .int(25600),
            ]))
        #expect(!result.isError)
        let input = try #require(backend.withState { $0.createdInputs.first })
        #expect(input.software == "Paper")
        #expect(input.memoryGb == 3)
        #expect(input.port == 25600)
        #expect(created.id == "new-id")
        #expect(result.structuredContent?["memoryMB"]?.intValue == 3072)

        #expect(
            try await call(
                tools, "create_server",
                .object(["name": .string("bad name"), "software": .string("Paper"), "version": .string("1.21")])
            ).isError)
        #expect(
            try await call(
                tools, "create_server",
                .object(["name": .string("ok"), "software": .string("Nope"), "version": .string("1.21")])
            ).isError)
        #expect(
            try await call(
                tools, "create_server",
                .object([
                    "name": .string("ok"), "software": .string("Paper"), "version": .string("1.21"), "port": .int(80),
                ])
            ).isError)
        #expect(backend.withState { $0.createdInputs.count } == 1)
    }

    @Test func versionsComparisonIgnoresCaseAndALeadingV() {
        #expect(MCVectorTools.sameVersion("V1.2", "1.2"))
        #expect(!MCVectorTools.sameVersion("1.2", "1.3"))
    }
}

private final class CreatedBox: @unchecked Sendable { var id: String? }

extension MCVectorToolsTests {
    @Test func managementResultsAreSortedJSONTextAndKeepStructuredContent() async throws {
        let backend = FakeBackend()
        let settings: MCPValue = .object([
            "memory_mb": .int(2048),
            "auto_restart": .bool(false),
        ])
        let players: MCPValue = .object([
            "whitelist": .array([.object(["name": .string("Alex")])])
        ])
        backend.withState {
            $0.managementResults["get_server_settings"] = settings
            $0.managementResults["list_players"] = players
        }

        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        for (name, expected, expectedText) in [
            ("get_server_settings", settings, "{\"auto_restart\":false,\"memory_mb\":2048}"),
            ("list_players", players, "{\"whitelist\":[{\"name\":\"Alex\"}]}"),
        ] {
            let result = try await call(tools, name)
            #expect(!result.isError, "\(name): \(result.text)")
            #expect(result.text == expectedText)

            let decoded = try JSONDecoder().decode(MCPValue.self, from: Data(result.text.utf8))
            #expect(decoded == expected)
            #expect(result.structuredContent == .object(["result": expected]))
        }
    }

    @Test func allManagementToolsDispatchThroughTheBackend() async throws {
        let cases: [(String, [String: MCPValue])] = [
            ("list_players", [:]),
            (
                "update_player_list",
                ["list": .string("whitelist"), "action": .string("add"), "value": .string("Steve")]
            ),
            ("list_backups", [:]), ("create_backup", ["name": .string("manual")]),
            ("restore_backup", ["name": .string("manual.zip")]),
            ("get_server_settings", [:]), ("update_server_settings", ["changes": .object(["memory_mb": .int(4096)])]),
            ("list_server_versions", [:]), ("upgrade_server", ["version": .string("1.21.5")]),
            ("update_plugins", [:]), ("toggle_plugin", ["file_name": .string("Example.jar")]),
            ("list_files", ["path": .string("")]),
            ("create_file_entry", ["parent": .string(""), "name": .string("notes.txt"), "directory": .bool(false)]),
            ("move_files", ["entries": .array([.string("notes.txt")]), "destination": .string("config")]),
            ("rename_file", ["path": .string("notes.txt"), "new_name": .string("new.txt")]),
            ("trash_files", ["entries": .array([.string("notes.txt")])]), ("clone_server", ["name": .string("copy")]),
            ("delete_server", [:]),
        ]
        for (name, arguments) in cases {
            let backend = FakeBackend()
            let context = makeContext(backend: backend)
            let result = try await call(MCVectorTools.tools(context: context), name, .object(arguments))
            #expect(!result.isError, "\(name): \(result.text)")
            #expect(backend.withState { $0.managementCalls.last } == name)
        }
    }

    @Test func backupFailurePreventsRestoreAndUpgradeAndOptOutIsConsumed() async throws {
        for name in ["restore_backup", "upgrade_server"] {
            let backend = FakeBackend()
            backend.withState { $0.managementFailures = ["create_backup"] }
            let context = makeContext(backend: backend)
            let raw: MCPValue = .object(name == "restore_backup" ? ["name": .string("safe.zip")] : [:])
            let tools = MCVectorTools.tools(context: context)
            #expect(try await call(tools, name, raw).isError)
            #expect(backend.withState { $0.managementCalls } == ["create_backup"])
            await context.choices.record(
                toolName: name, arguments: jsonValue(raw), choices: ApprovalChoices(backupFirst: false))
            #expect(!(try await call(tools, name, raw)).isError)
            #expect(backend.withState { $0.managementCalls.last } == name)
            #expect(await context.choices.take(toolName: name, arguments: jsonValue(raw)) == nil)
        }
    }

    @Test func managementFileToolsRejectTraversalAndExecutableWrites() async throws {
        let backend = FakeBackend()
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        #expect(
            try await call(
                tools, "move_files", .object(["entries": .array([.string("../secret")]), "destination": .string("")])
            ).isError)
        #expect(
            try await call(
                tools, "create_file_entry",
                .object(["parent": .string(""), "name": .string("run.sh"), "directory": .bool(false)])
            ).isError)
        #expect(
            try await call(
                tools, "rename_file", .object(["path": .string("notes.txt"), "new_name": .string("run.command")])
            ).isError)
        #expect(backend.withState { $0.managementCalls.isEmpty })
    }

    @Test func pluginVersionsReportCompatibilityAndChosenVersionReachesPrepare() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.versions = [
                PluginVersionRecord(
                    id: "old", name: "1.0", gameVersions: ["1.21.4"], loaders: ["paper"], published: nil),
                PluginVersionRecord(id: "new", name: "2.0", gameVersions: ["1.22"], loaders: ["paper"], published: nil),
            ]
            $0.prepared = installPreview(artifacts: [
                artifact(id: "abc", title: "Homes", version: "1.0", fileName: "Homes.jar")
            ])
        }
        let context = makeContext(backend: backend)
        let tools = MCVectorTools.tools(context: context)
        let versions = try await call(tools, "list_plugin_versions", .object(["id": .string("modrinth:abc")]))
        #expect(!versions.isError)
        let raw: MCPValue = .object(["id": .string("modrinth:abc"), "version": .string("new")])
        await context.choices.record(
            toolName: "install_plugin", arguments: jsonValue(raw), choices: ApprovalChoices(pluginVersionID: "old"))
        #expect(!(try await call(tools, "install_plugin", raw)).isError)
        #expect(backend.withState { $0.preparedVersionIDs } == ["old"])
    }
}

extension MCVectorToolsTests {
    @Test func upgradePlansMatchCanonicalArgumentsAndAreConsumedOnce() async throws {
        let plans = AssistantUpgradePlans()
        let storedArguments: JSONValue = .object(["software": .string("Paper"), "version": .string("1.21.5")])
        let reorderedArguments: JSONValue = .object(["version": .string("1.21.5"), "software": .string("Paper")])
        try await plans.store("approved-plan", serverID: "srv", arguments: storedArguments)
        #expect(try await plans.take(serverID: "other", arguments: reorderedArguments) == nil)
        #expect(try await plans.take(serverID: "srv", arguments: .object([:])) == nil)
        #expect(try await plans.take(serverID: "srv", arguments: reorderedArguments) == "approved-plan")
        #expect(try await plans.take(serverID: "srv", arguments: storedArguments) == nil)
    }
}
