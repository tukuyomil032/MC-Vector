// SPDX-License-Identifier: GPL-3.0-or-later
// swiftlint:disable type_body_length
// The tool catalog is one table of schemas and handlers by design.

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore

/// Everything the tools need to act on the conversation's server.
struct MCVectorToolContext: Sendable {
    let binding: ServerBinding
    let backend: any AssistantBackend
    let choices: ApprovalChoiceStore
    let plugins: PluginRecordCache
    let localizer: MCVectorAssistantLocalizer
    /// Called after `create_server` succeeds, so the app can bind the conversation to the new server.
    let onServerCreated: @Sendable (CreatedServerInfo) async -> Void
    /// Called with the server's id after a tool that can change its files has run.
    let onFilesChanged: @Sendable (String) async -> Void

    init(
        binding: ServerBinding,
        backend: any AssistantBackend,
        plugins: PluginRecordCache,
        choices: ApprovalChoiceStore = ApprovalChoiceStore(),
        localizer: @escaping MCVectorAssistantLocalizer = MCVectorAssistantLocalization.bundleLocalizer,
        onFilesChanged: @escaping @Sendable (String) async -> Void = { _ in },
        onServerCreated: @escaping @Sendable (CreatedServerInfo) async -> Void
    ) {
        self.binding = binding
        self.backend = backend
        self.plugins = plugins
        self.choices = choices
        self.localizer = localizer
        self.onFilesChanged = onFilesChanged
        self.onServerCreated = onServerCreated
    }

    /// Core errors carry stable codes; tool errors should use the app's language catalog.
    /// Unknown codes fall back to the generic catalog entry, then the core's English message.
    func errorMessage(for error: any Error) -> String {
        guard let coreError = error as? CoreError else { return error.localizedDescription }

        let key = coreError.localizationKey
        let localized = localizer(key, [:])
        if localized != key { return localized }

        let fallbackKey = "error.unknown"
        let fallback = localizer(fallbackKey, [:])
        return fallback == fallbackKey ? coreError.message : fallback
    }

    /// The conversation's server, or the error the model sees when there is none.
    func requireServerID() throws -> String {
        guard let serverID = binding.current.serverID else {
            throw ToolArgumentError("No server is selected yet. Create one with create_server first.")
        }
        return serverID
    }

    func requireControl() throws -> any ServerControl {
        guard let control = binding.current.control else {
            throw ToolArgumentError("The app cannot control this server right now.")
        }
        return control
    }
}

/// The MC-Vector tools behind the assistant's MCP server: reading and changing one server's
/// properties, config files, plugins and process, and creating a new server.
///
/// Paths are relative to the server folder. Results are short text plus structured content.
/// Failures come back as tool errors carrying the core's message. Every tool that changes
/// something is covered by an approval card before it runs (see `MCVectorPreviewProvider`).
public enum MCVectorTools {
    /// The tool names, in the order they are offered.
    public static let toolNames =
        [
            "get_server_properties", "update_server_properties", "read_config_file", "write_config_file",
            "search_plugins", "list_plugins", "install_plugin", "remove_plugin",
            "get_server_status", "start_server", "stop_server", "restart_server", "send_command", "read_recent_logs",
        ] + managementNames + ["create_server"]

    /// Registers every tool on `server`. `create_server` is registered only when the conversation
    /// has no server yet; a conversation bound to a server works on that server only.
    static func register(on server: MCPServer, context: MCVectorToolContext) async {
        for tool in tools(context: context) { await server.register(tool) }
    }

    static func tools(context: MCVectorToolContext) -> [MCPTool] {
        var tools = [
            getServerProperties(context), updateServerProperties(context), readConfigFile(context),
            writeConfigFile(context),
            searchPlugins(context), listPlugins(context), installPlugin(context), removePlugin(context),
            serverStatus(context),
            serverControl(
                "start_server", "Start the server. Asks for the EULA or a Java runtime when they are missing.", context),
            serverControl("stop_server", "Stop the server. Connected players are disconnected.", context),
            serverControl("restart_server", "Restart the server. Connected players are disconnected.", context),
            sendCommand(context), readRecentLogs(context),
        ]
        tools += managementTools(context)
        if context.binding.current.serverID == nil { tools.append(createServer(context)) }
        return tools
    }

    // MARK: Properties and config files

    private static func getServerProperties(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "get_server_properties", "Read the server's server.properties as key/value pairs.",
            properties: [:], required: [], context: context, readOnly: true
        ) { _ in
            let entries = try await context.backend.serverProperties(id: try context.requireServerID())
            let text = entries.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
            let values = Dictionary(
                entries.map { ($0.key, MCPValue.string($0.value)) }, uniquingKeysWith: { _, last in last })
            return MCPToolResult(
                text: text.isEmpty ? "server.properties is empty." : text,
                structuredContent: .object(["properties": .object(values)]))
        }
    }

    private static func updateServerProperties(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "update_server_properties",
            "Change server.properties values. Keys that do not exist yet are added. The server must be restarted for changes to apply.",
            properties: [
                "changes": stringMap("Property names and their new values, for example {\"max-players\": \"30\"}.")
            ],
            required: ["changes"], context: context, destructive: false
        ) { arguments in
            let changes = try arguments.scalarMap("changes")
            try PropertiesText.validate(changes: changes)
            let serverID = try context.requireServerID()
            let updates = changes.keys.sorted().map { PropertyUpdate(key: $0, value: changes[$0] ?? "") }
            let result = try await context.backend.saveServerProperties(id: serverID, updates: updates)
            let listed = updates.map { "\($0.key)=\($0.value)" }.joined(separator: ", ")
            var text =
                "Updated \(updates.count) \(updates.count == 1 ? "property" : "properties") (\(listed)). Restart the server for the changes to apply."
            var structured: [String: MCPValue] = [
                "changed": .object(changes.mapValues(MCPValue.string)), "restartRequired": .bool(true),
            ]
            if let port = result.portChangedTo {
                text += " The server port is now \(port)."
                structured["port"] = .int(Int(port))
            }
            return MCPToolResult(text: text, structuredContent: .object(structured))
        }
    }

    private static let readLimit = 100_000

    private static func readConfigFile(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "read_config_file",
            "Read a text configuration file inside the server folder (for example bukkit.yml or plugins/Essentials/config.yml).",
            properties: ["path": string("Path relative to the server folder.")], required: ["path"],
            context: context, readOnly: true
        ) { arguments in
            let path = try ServerPath.validated(try arguments.string("path"))
            let document: TextDocumentInfo
            do {
                document = try await context.backend.readText(id: try context.requireServerID(), relative: path)
            } catch let error as CoreError {
                guard error.code == "server.operation_failed",
                    error.message.localizedCaseInsensitiveContains("no such file or directory")
                        || error.message.localizedCaseInsensitiveContains("does not exist")
                else { throw error }
                let key = "error.files.not_found"
                let localized = context.localizer(key, ["path": path])
                throw ToolArgumentError(localized == key ? "No file at \(path)." : localized)
            }
            let truncated = document.text.count > readLimit
            let text = truncated ? String(document.text.prefix(readLimit)) : document.text
            return MCPToolResult(
                text: truncated ? text + "\n[truncated after \(readLimit) characters]" : text,
                structuredContent: .object([
                    "path": .string(path), "content": .string(text), "truncated": .bool(truncated),
                ])
            )
        }
    }

    private static func writeConfigFile(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "write_config_file",
            "Replace a text configuration file inside the server folder with new contents, creating it when it does not exist. Read the file first and send the whole new text.",
            properties: [
                "path": string("Path relative to the server folder."),
                "content": string("The complete new contents of the file."),
            ], required: ["path", "content"], context: context, destructive: false
        ) { arguments in
            let path = try ServerPath.validatedForWrite(try arguments.string("path"))
            let content = try arguments.string("content")
            let serverID = try context.requireServerID()
            let existing = try? await context.backend.readText(id: serverID, relative: path)
            let document = TextDocumentInfo(
                text: content,
                hasBom: existing?.hasBom ?? false,
                lineEnding: existing?.lineEnding ?? .lf,
                mixedLineEndings: false
            )
            try await context.backend.writeText(id: serverID, relative: path, document: document)
            return MCPToolResult(
                text: "Wrote \(path) (\(content.utf8.count) bytes).",
                structuredContent: .object([
                    "path": .string(path), "bytes": .int(content.utf8.count), "created": .bool(existing == nil),
                ])
            )
        }
    }

    // MARK: Plugins

    private static func searchPlugins(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "search_plugins",
            "Search Modrinth, Hangar and SpigotMC for plugins or mods that fit this server's software and Minecraft version. Pass an id from the results to install_plugin.",
            properties: [
                "query": string("Search terms, for example \"homes\" or \"world protection\"."),
                "source": string("Optional: modrinth, hangar or spigot. Searches every supported source when omitted."),
            ], required: ["query"], context: context, readOnly: true
        ) { arguments in
            let query = try arguments.string("query").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { throw ToolArgumentError("The query must not be empty.") }
            let serverID = try context.requireServerID()
            let profile = try await context.backend.serverProfile(id: serverID)
            let support = context.backend.pluginSupport(software: profile.software)
            let available = support.sources.map(PluginSourceName.init(core:))
            guard !available.isEmpty else {
                throw ToolArgumentError("\(profile.software) servers do not load plugins or mods from these sites.")
            }
            var sources = available
            if let requested = try arguments.optionalString("source") {
                guard let name = PluginSourceName(argument: requested), available.contains(name) else {
                    throw ToolArgumentError(
                        "This server can search: \(available.map(\.rawValue).joined(separator: ", ")).")
                }
                sources = [name]
            }
            let perSource: UInt32 = sources.count == 1 ? 10 : 5
            let outcomes = await searchEachSource(
                sources, query: query, profile: profile, limit: perSource, backend: context.backend)
            var records: [PluginProjectRecord] = []
            var failures: [String] = []
            for outcome in outcomes {
                switch outcome.result {
                case .success(let page): records += page.items
                case .failure(let error):
                    failures.append("\(outcome.source.displayName): \(context.errorMessage(for: error))")
                }
            }
            if records.isEmpty, !failures.isEmpty {
                throw ToolArgumentError("Search failed. " + failures.joined(separator: " "))
            }
            for record in records { await context.plugins.store(record) }
            return searchResult(query: query, records: records, failures: failures)
        }
    }

    private struct SearchOutcome: Sendable {
        let source: PluginSourceName
        let result: Result<PluginSearchPage, any Error>
    }

    private static func searchEachSource(
        _ sources: [PluginSourceName], query: String, profile: ServerProfile, limit: UInt32,
        backend: any AssistantBackend
    ) async -> [SearchOutcome] {
        await withTaskGroup(of: (Int, SearchOutcome).self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask {
                    let input = PluginSearchInput(
                        source: source.core, query: query, software: profile.software, gameVersion: profile.version,
                        offset: 0, limit: limit, sort: .relevance, category: nil
                    )
                    do {
                        return (
                            index,
                            SearchOutcome(source: source, result: .success(try await backend.searchPlugins(input)))
                        )
                    } catch { return (index, SearchOutcome(source: source, result: .failure(error))) }
                }
            }
            var collected: [(Int, SearchOutcome)] = []
            for await item in group { collected.append(item) }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func searchResult(query: String, records: [PluginProjectRecord], failures: [String]) -> MCPToolResult
    {
        guard !records.isEmpty else {
            return MCPToolResult(
                text: "No plugins matched \"\(query)\".",
                structuredContent: .object(["query": .string(query), "results": .array([])]))
        }
        var lines: [String] = []
        var values: [MCPValue] = []
        for (index, record) in records.enumerated() {
            let reference = PluginReference(project: record.project)
            let compatibility = describe(record.compatibility)
            let sourceName = PluginSourceName(core: record.source).displayName
            lines.append(
                "\(index + 1). \(record.name) by \(record.author) [\(reference.id)] \(sourceName), \(record.downloads) downloads, \(compatibility). \(record.summary)"
            )
            values.append(
                .object([
                    "id": .string(reference.id), "name": .string(record.name), "author": .string(record.author),
                    "summary": .string(record.summary),
                    "source": .string(PluginSourceName(core: record.source).rawValue),
                    "downloads": .int(Int(clamping: record.downloads)), "compatibility": .string(compatibility),
                    "supportedVersions": .array(record.supportedVersions.prefix(8).map(MCPValue.string)),
                    "projectURL": .string(record.projectUrl),
                ]))
        }
        if !failures.isEmpty { lines.append("Some sources failed: " + failures.joined(separator: " ")) }
        return MCPToolResult(
            text: lines.joined(separator: "\n"),
            structuredContent: .object([
                "query": .string(query), "results": .array(values),
                "failures": .array(failures.map(MCPValue.string)),
            ]))
    }

    private static func describe(_ compatibility: PluginCompatibility) -> String {
        switch compatibility {
        case .compatible: "compatible with this server"
        case .incompatible: "not compatible with this server"
        case .unknown: "compatibility unknown"
        }
    }

    private static func listPlugins(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "list_plugins", "List the plugins or mods installed on the server.", properties: [:], required: [],
            context: context, readOnly: true
        ) { _ in
            let serverID = try context.requireServerID()
            let installed = try await context.backend.installedPlugins(id: serverID)
            guard !installed.isEmpty else {
                return MCPToolResult(
                    text: "No plugins are installed.", structuredContent: .object(["plugins": .array([])]))
            }
            var lines: [String] = []
            var values: [MCPValue] = []
            for plugin in installed {
                var line = "- \(plugin.fileName) (\(plugin.enabled ? "enabled" : "disabled"))"
                var value: [String: MCPValue] = [
                    "fileName": .string(plugin.fileName), "enabled": .bool(plugin.enabled),
                ]
                if let origin = plugin.origin {
                    let reference = PluginReference(project: origin.project)
                    line += " from \(reference.source.displayName), version \(origin.version)"
                    value["id"] = .string(reference.id)
                    value["version"] = .string(origin.version)
                }
                lines.append(line)
                values.append(.object(value))
            }
            return MCPToolResult(
                text: lines.joined(separator: "\n"), structuredContent: .object(["plugins": .array(values)]))
        }
    }

    private static func installPlugin(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "install_plugin",
            "Install a plugin or mod from search_plugins results, with its required dependencies. "
                + "Installs the newest version that fits the server. The server must be restarted to load it.",
            properties: [
                "id": string("The plugin id exactly as search_plugins returned it, for example modrinth:AANobbMI."),
                "source": string("Optional: modrinth, hangar or spigot. Only needed when the id has no source prefix."),
                "version": string("Optional version ID or name to preselect for approval."),
            ], required: ["id"], context: context, destructive: false
        ) { arguments in
            let reference = try PluginReference.parse(
                id: try arguments.string("id"), source: try arguments.optionalString("source"))
            let choices = await context.choices.take(toolName: "install_plugin", arguments: arguments.json)
            let requested = try choices?.pluginVersionID ?? arguments.optionalString("version")
            let serverID = try context.requireServerID()
            guard let project = reference.project else { throw ToolArgumentError("The plugin id is not valid.") }
            let record = await resolvePluginRecord(
                reference: reference, project: project, backend: context.backend, cache: context.plugins)
            let profile = try await context.backend.serverProfile(id: serverID)
            let versions = try await context.backend.pluginVersions(project: project, software: profile.software)
            let versionID =
                requested.flatMap { hint in versions.first { $0.id == hint || $0.name == hint }?.id ?? hint }
                ?? versions.first { compatible($0, profile: profile, backend: context.backend) }?.id
            if choices?.backupFirst == true { try await backUp(serverID, context: context) }
            let prepared = try await context.backend.preparePluginInstall(
                id: serverID, project: project, versionID: versionID)
            try checkInstallPolicy(prepared)
            guard let token = prepared.token else {
                throw ToolArgumentError("The core did not prepare an installation.")
            }
            let main = prepared.artifacts.first { !$0.dependency } ?? prepared.artifacts.first
            let result = try await context.backend.executePluginInstall(
                token: token, confirmedDependencyIDs: prepared.missingDependencyIds)
            let directory = prepared.targetDirectory
            let files = result.installedFileNames.map { "\(directory)/\($0)" }
            let name = record?.name ?? main?.title ?? reference.id
            let text =
                "Installed \(name)\(main.map { " \($0.version)" } ?? "") as \(files.joined(separator: ", ")). Restart the server to load it."
            return MCPToolResult(
                text: text,
                structuredContent: .object([
                    "id": .string(reference.id), "name": .string(name), "version": .string(main?.version ?? ""),
                    "files": .array(files.map(MCPValue.string)), "restartRequired": .bool(true),
                ]))
        }
    }

    /// Refuses the installs the core's own policy refuses, with the reason the model can pass on.
    static func checkInstallPolicy(_ prepared: PluginInstallPreview) throws {
        switch prepared.policy {
        case .externalDownload:
            let url =
                prepared.externalUrl.map {
                    " Download it from \($0) and place it in the server's \(prepared.targetDirectory) folder."
                } ?? ""
            throw ToolArgumentError("This plugin cannot be downloaded automatically." + url)
        case .incompletePreview:
            throw ToolArgumentError("The plugin's files could not be resolved.")
        case .incompatible:
            throw ToolArgumentError(
                "No version of this plugin is compatible with \(prepared.serverSoftware) \(prepared.serverVersion).")
        case .unverifiedBlocked:
            throw ToolArgumentError(
                "The download has no checksum, and unverified downloads are switched off in MC-Vector's settings.")
        case .confirm:
            break
        }
    }

    static func sameVersion(_ lhs: String, _ rhs: String) -> Bool {
        func normalized(_ value: String) -> String {
            var text = value.trimmingCharacters(in: .whitespaces).lowercased()
            if text.hasPrefix("v") { text.removeFirst() }
            return text
        }
        return normalized(lhs) == normalized(rhs)
    }

    private static func removePlugin(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "remove_plugin",
            "Remove an installed plugin or mod by its file name (see list_plugins). Its configuration folder is kept. The server must be stopped.",
            properties: ["file_name": string("The jar's file name, for example EssentialsX-2.21.0.jar.")],
            required: ["file_name"], context: context, destructive: true
        ) { arguments in
            let fileName = try ServerPath.validatedFileName(try arguments.string("file_name"))
            let serverID = try context.requireServerID()
            let installed = try await context.backend.installedPlugins(id: serverID)
            guard installed.contains(where: { $0.fileName == fileName }) else {
                let names = installed.map(\.fileName).joined(separator: ", ")
                throw ToolArgumentError(
                    "No installed plugin is named \(fileName)." + (names.isEmpty ? "" : " Installed: \(names)."))
            }
            let choices = await context.choices.take(toolName: "remove_plugin", arguments: arguments.json)
            if choices?.backupFirst == true { try await backUp(serverID, context: context) }
            try await context.backend.uninstallPlugin(id: serverID, fileName: fileName)
            return MCPToolResult(
                text: "Removed \(fileName).", structuredContent: .object(["removed": .string(fileName)]))
        }
    }

    // MARK: Server process

    /// Whether the server is running and how many players are online (the start, stop and
    /// restart tools report the same).
    private static func serverStatus(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "get_server_status", "Check whether the server is running, and how many players are online.",
            properties: [:], required: [], context: context, readOnly: true
        ) { _ in
            let control = try context.requireControl()
            _ = try context.requireServerID()
            let running = await control.isRunning
            return await stateResult(
                running ? "The server is running." : "The server is stopped.", action: "status", control: control)
        }
    }

    private static func serverControl(_ name: String, _ description: String, _ context: MCVectorToolContext) -> MCPTool
    {
        tool(
            name, description, properties: [:], required: [], context: context,
            destructive: name != "start_server"
        ) { _ in
            let control = try context.requireControl()
            _ = try context.requireServerID()
            let wasRunning = await control.isRunning
            switch name {
            case "start_server":
                guard !wasRunning else {
                    return await stateResult("The server is already running.", action: "start", control: control)
                }
                try await control.start()
                return await stateResult("Start requested. The server is starting.", action: "start", control: control)
            case "stop_server":
                guard wasRunning else {
                    return await stateResult("The server is not running.", action: "stop", control: control)
                }
                try await control.stop()
                return await stateResult("The server is stopping.", action: "stop", control: control)
            default:
                try await control.restart()
                return await stateResult(
                    "Restart requested. The server is restarting.", action: "restart", control: control)
            }
        }
    }

    private static func stateResult(_ text: String, action: String, control: any ServerControl) async -> MCPToolResult {
        let running = await control.isRunning
        let players = await control.onlinePlayers
        var structured: [String: MCPValue] = ["action": .string(action), "running": .bool(running)]
        if let players { structured["onlinePlayers"] = .int(players) }
        return MCPToolResult(text: text, structuredContent: .object(structured))
    }

    /// The console command as it is sent: one line, without a leading slash.
    static func normalizedCommand(_ raw: String) throws -> String {
        var command = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if command.hasPrefix("/") { command.removeFirst() }
        guard !command.isEmpty else { throw ToolArgumentError("The command must not be empty.") }
        guard !command.contains(where: \.isNewline) else {
            throw ToolArgumentError("The command must be a single line.")
        }
        guard command.count <= 1000 else { throw ToolArgumentError("The command is too long.") }
        return command
    }

    private static func sendCommand(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "send_command",
            "Send one command to the running server's console, without the leading slash (for example \"say hello\" or \"whitelist add Steve\").",
            properties: ["command": string("The console command.")], required: ["command"], context: context,
            destructive: false
        ) { arguments in
            let command = try normalizedCommand(try arguments.string("command"))
            let serverID = try context.requireServerID()
            if let control = context.binding.current.control {
                let running = await control.isRunning
                if !running { throw ToolArgumentError("The server is not running. Start it first.") }
            }
            try await context.backend.sendCommand(id: serverID, command: command)
            return MCPToolResult(text: "Sent: \(command)", structuredContent: .object(["command": .string(command)]))
        }
    }

    private static func readRecentLogs(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "read_recent_logs", "Read the newest lines of the server console (up to 500).",
            properties: [
                "lines": integer("How many lines to return (1 to 500). Defaults to 100.", minimum: 1, maximum: 500)
            ],
            required: [], context: context, readOnly: true
        ) { arguments in
            let count = try arguments.optionalInt("lines", in: 1...500) ?? 100
            let control = try context.requireControl()
            _ = try context.requireServerID()
            let lines = await control.recentLogLines(limit: count)
            return MCPToolResult(
                text: lines.isEmpty ? "The console has no lines yet." : lines.joined(separator: "\n"),
                structuredContent: .object([
                    "lines": .array(lines.map(MCPValue.string)), "count": .int(lines.count),
                ])
            )
        }
    }

    // MARK: Server creation

    /// A validated `create_server` request, shared with the approval preview.
    struct ServerRequest: Equatable, Sendable {
        let name: String
        let software: String
        let version: String
        let memoryGB: Int
        let port: Int

        var memoryMB: Int { memoryGB * 1024 }
    }

    static func serverRequest(_ arguments: ToolArguments, backend: any AssistantBackend) throws -> ServerRequest {
        let name = try arguments.string("name").trimmingCharacters(in: .whitespacesAndNewlines)
        guard backend.isValidServerName(name) else {
            throw ToolArgumentError("The name may only use letters, numbers, '_' and '-' (up to 128 characters).")
        }
        let requestedSoftware = try arguments.string("software").trimmingCharacters(in: .whitespacesAndNewlines)
        let options = backend.softwareOptions()
        guard let software = options.first(where: { $0.name.caseInsensitiveCompare(requestedSoftware) == .orderedSame })
        else {
            throw ToolArgumentError(
                "Unknown software '\(requestedSoftware)'. Choose one of: \(options.map(\.name).joined(separator: ", "))."
            )
        }
        let version = try arguments.string("version").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !version.isEmpty, version.count <= 64,
            !version.contains(where: { $0.isWhitespace || $0 == "/" || $0 == "\\" })
        else {
            throw ToolArgumentError("The version must be a Minecraft version such as 1.21.4.")
        }
        let memoryMB = try arguments.optionalInt("memory_mb", in: 512...65_536) ?? 2048
        let port = try arguments.optionalInt("port", in: 1024...65535) ?? 25565
        return ServerRequest(
            name: name, software: software.name, version: version, memoryGB: max(1, (memoryMB + 1023) / 1024),
            port: port)
    }

    private static func createServer(_ context: MCVectorToolContext) -> MCPTool {
        tool(
            "create_server",
            "Create a new Minecraft server and download its jar. Use this only when no server exists for the conversation yet.",
            properties: [
                "name": string("The server's name: letters, numbers, '_' and '-' only."),
                "software": string("The server software, for example Paper, Vanilla, Purpur, Fabric or Forge."),
                "version": string("The Minecraft version, for example 1.21.4."),
                "memory_mb": integer(
                    "Memory in megabytes, rounded up to whole gigabytes. Defaults to 2048.", minimum: 512,
                    maximum: 65_536),
                "port": integer(
                    "The server port from 1024 to 65535. Defaults to 25565.", minimum: 1024, maximum: 65535),
            ], required: ["name", "software", "version"], context: context, destructive: false
        ) { arguments in
            let request = try serverRequest(arguments, backend: context.backend)
            let input = NewServerInput(
                operationId: UUID().uuidString.lowercased(), name: request.name, profileName: nil, groupName: nil,
                software: request.software, version: request.version, port: UInt32(request.port),
                memoryGb: UInt32(request.memoryGB), templateId: nil, importToken: nil
            )
            let created = try await context.backend.createServer(input)
            await context.onServerCreated(created)
            var text =
                "Created the server \(created.server.name) (\(request.software) \(request.version), port \(request.port), \(request.memoryMB) MB)."
            if !created.jarInstalled {
                text +=
                    " The server jar could not be downloaded automatically; the user must place it in the server folder."
            }
            return MCPToolResult(
                text: text,
                structuredContent: .object([
                    "id": .string(created.server.id), "name": .string(created.server.name),
                    "software": .string(request.software), "version": .string(request.version),
                    "port": .int(request.port), "memoryMB": .int(request.memoryMB),
                    "jarInstalled": .bool(created.jarInstalled),
                ]))
        }
    }

    static let managementNames = [
        "list_players", "update_player_list", "list_backups", "create_backup", "restore_backup", "get_server_settings",
        "update_server_settings", "list_server_versions", "upgrade_server", "list_plugin_versions", "update_plugins",
        "toggle_plugin", "list_files", "create_file_entry", "move_files", "rename_file", "trash_files", "clone_server",
        "delete_server",
    ]

    static func compatible(_ version: PluginVersionRecord, profile: ServerProfile, backend: any AssistantBackend)
        -> Bool
    {
        let loader = backend.pluginSupport(software: profile.software).loader.lowercased()
        return (version.gameVersions.isEmpty || version.gameVersions.contains(profile.version))
            && (version.loaders.isEmpty || version.loaders.contains { $0.lowercased() == loader })
    }

    private struct ManagementToolSpec {
        let name: String
        let description: String
        let properties: [String: MCPValue]
        let required: [String]
        let readOnly: Bool
    }

    private static let managementSpecs: [ManagementToolSpec] = {
        let array: MCPValue = .object([
            "type": .string("array"), "items": .object(["type": .string("string")]), "minItems": .int(1),
        ])
        return [
            .init(
                name: "list_players",
                description: "List the server's whitelist, operators, banned players and banned IPs.",
                properties: [:], required: [], readOnly: true
            ),
            .init(
                name: "update_player_list",
                description: "Add or remove a player name or IP from whitelist, ops, banned_players or "
                    + "banned_ips; list, action and value select the change.",
                properties: [
                    "list": string("whitelist, ops, banned_players or banned_ips"), "action": string("add or remove"),
                    "value": string("Player name or IP"),
                ],
                required: ["list", "action", "value"], readOnly: false
            ),
            .init(
                name: "list_backups",
                description: "List the server's available backups, including their names and restore details.",
                properties: [:], required: [], readOnly: true
            ),
            .init(
                name: "create_backup",
                description: "Create a backup of the conversation's server; name is an optional backup name.",
                properties: ["name": string("Optional backup name")], required: [], readOnly: false
            ),
            .init(
                name: "restore_backup",
                description: "Restore the named backup to the conversation's server; name must match "
                    + "an available backup.",
                properties: ["name": string("Backup name")], required: ["name"], readOnly: false
            ),
            .init(
                name: "get_server_settings",
                description: "Return the conversation server's registered settings, including software, version, "
                    + "memory and port.",
                properties: [:], required: [], readOnly: true
            ),
            .init(
                name: "update_server_settings",
                description: "Change registered settings with changes keyed by memory_mb, port, java_path, "
                    + "jvm_args, auto_restart_on_crash, max_auto_restarts, auto_restart_delay_sec, "
                    + "auto_backup_enabled, auto_backup_interval_min, notify_on_crash, notify_on_start, "
                    + "notify_on_high_cpu or notify_high_cpu_threshold; use upgrade_server for software or version changes.",
                properties: ["changes": stringMap("Settings to change, using snake_case keys")],
                required: ["changes"], readOnly: false
            ),
            .init(
                name: "list_server_versions",
                description: "List the current server version and available upgrade candidates; software optionally "
                    + "selects a server software.",
                properties: ["software": string("Optional server software")], required: [], readOnly: true
            ),
            .init(
                name: "upgrade_server",
                description: "Upgrade the server to an optional target software and version; omitted values keep "
                    + "the current software or select the latest version.",
                properties: [
                    "software": string("Optional target software"), "version": string("Optional target version"),
                ],
                required: [], readOnly: false
            ),
            .init(
                name: "list_plugin_versions",
                description: "List available versions for a plugin project ID, with compatibility information for "
                    + "this server.",
                properties: ["id": string("Plugin project ID")], required: ["id"], readOnly: true
            ),
            .init(
                name: "update_plugins",
                description: "Update installed plugins that have a newer compatible version available.",
                properties: [:], required: [], readOnly: false
            ),
            .init(
                name: "toggle_plugin",
                description: "Enable or disable an installed plugin by its file_name jar name.",
                properties: ["file_name": string("Installed jar name")], required: ["file_name"], readOnly: false
            ),
            .init(
                name: "list_files",
                description: "List files and directories under the server folder; path is relative to that folder and "
                    + "an empty path selects its root.",
                properties: ["path": string("Relative directory; empty for server root")], required: [], readOnly: true
            ),
            .init(
                name: "create_file_entry",
                description: "Create a file or directory; parent is a relative directory, name is the new entry name, "
                    + "and directory selects its type.",
                properties: [
                    "parent": string("Relative parent directory"), "name": string("Entry name"),
                    "directory": .object(["type": .string("boolean")]),
                ],
                required: ["parent", "name", "directory"], readOnly: false
            ),
            .init(
                name: "move_files",
                description: "Move one or more relative file paths in entries into the relative destination directory.",
                properties: ["entries": array, "destination": string("Relative destination directory")],
                required: ["entries", "destination"], readOnly: false
            ),
            .init(
                name: "rename_file",
                description: "Rename the relative file or directory at path to new_name within its parent directory.",
                properties: ["path": string("Relative path"), "new_name": string("New entry name")],
                required: ["path", "new_name"], readOnly: false
            ),
            .init(
                name: "trash_files",
                description: "Move the relative file or directory paths in entries to the system trash.",
                properties: ["entries": array], required: ["entries"], readOnly: false
            ),
            .init(
                name: "clone_server",
                description: "Clone the conversation's server under the supplied new name and return the created "
                    + "server details.",
                properties: ["name": string("New server name")], required: ["name"], readOnly: false
            ),
            .init(
                name: "delete_server",
                description: "Delete the conversation's server and its managed files.",
                properties: [:], required: [], readOnly: false
            ),
        ]
    }()

    private static func managementTools(_ context: MCVectorToolContext) -> [MCPTool] {
        managementSpecs.map { spec in managementTool(spec, context: context) }
    }

    private static func managementTool(_ spec: ManagementToolSpec, context: MCVectorToolContext) -> MCPTool {
        tool(
            spec.name, spec.description,
            properties: spec.properties, required: spec.required, context: context, readOnly: spec.readOnly,
            destructive: !spec.readOnly
        ) { args in
            try await executeManagement(spec.name, args: args, context: context)
        }
    }

    private static func executeManagement(
        _ name: String, args: ToolArguments, context: MCVectorToolContext
    ) async throws -> MCPToolResult {
        let serverID = try context.requireServerID()
        try managementArguments(name, args)
        let choice = await context.choices.take(toolName: name, arguments: args.json)
        if ["restore_backup", "upgrade_server"].contains(name), choice?.backupFirst != false {
            try await backUp(serverID, context: context)
        }
        let value = try await managementValue(name, args: args, serverID: serverID, context: context)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let encoded = try encoder.encode(value)
        return MCPToolResult(
            text: String(decoding: encoded, as: UTF8.self),
            structuredContent: .object(["result": value])
        )
    }

    /// The backup the approval card offers. When it fails, so does the tool, before it changes anything.
    private static func backUp(_ serverID: String, context: MCVectorToolContext) async throws {
        _ = try await context.backend.management(
            "create_backup", id: serverID, arguments: ToolArguments(.object([:])))
    }

    private static func managementValue(
        _ name: String, args: ToolArguments, serverID: String, context: MCVectorToolContext
    ) async throws -> MCPValue {
        guard name == "list_plugin_versions" else {
            return try await context.backend.management(name, id: serverID, arguments: args)
        }
        let reference = try PluginReference.parse(id: args.string("id"), source: nil)
        guard let project = reference.project else { throw ToolArgumentError("Invalid plugin project.") }
        let profile = try await context.backend.serverProfile(id: serverID)
        let versions = try await context.backend.pluginVersions(project: project, software: profile.software)
        return .array(
            versions.map { version in
                var fields = toolValue(version).objectValue ?? [:]
                fields["compatible"] = .bool(compatible(version, profile: profile, backend: context.backend))
                return .object(fields)
            })
    }

    static func managementArguments(_ name: String, _ args: ToolArguments) throws {
        func directory(_ key: String) throws {
            let path = try args.string(key)
            if !path.isEmpty { _ = try ServerPath.validated(path) }
        }
        switch name {
        case "update_player_list":
            guard ["whitelist", "ops", "banned_players", "banned_ips"].contains(try args.string("list")),
                ["add", "remove"].contains(try args.string("action")),
                !(try args.string("value")).isEmpty
            else { throw ToolArgumentError("Invalid player list mutation.") }
        case "update_server_settings": _ = try args.scalarMap("changes")
        case "list_files":
            if let path = try args.optionalString("path"), !path.isEmpty { _ = try ServerPath.validated(path) }
        case "create_file_entry":
            try directory("parent")
            let fileName = try ServerPath.validatedFileName(args.string("name"))
            _ = try args.bool("directory")
            _ = try ServerPath.validatedForWrite(fileName)
        case "move_files", "trash_files":
            for path in try args.strings("entries") { _ = try ServerPath.validatedForWrite(path) }
            if name == "move_files" { try directory("destination") }
        case "rename_file":
            _ = try ServerPath.validatedForWrite(args.string("path"))
            _ = try ServerPath.validatedForWrite(ServerPath.validatedFileName(args.string("new_name")))
        case "toggle_plugin": _ = try ServerPath.validatedFileName(args.string("file_name"))
        case "restore_backup": _ = try ServerPath.validatedFileName(args.string("name"))
        case "create_backup":
            if let fileName = try args.optionalString("name") { _ = try ServerPath.validatedFileName(fileName) }
        default: break
        }
    }

    // MARK: Schema helpers

    // The per-tool server context is needed for localized failures in the common handler.
    // swiftlint:disable:next function_parameter_count
    private static func tool(
        _ name: String,
        _ description: String,
        properties: [String: MCPValue],
        required: [String],
        context: MCVectorToolContext,
        readOnly: Bool? = nil,
        destructive: Bool? = nil,
        run: @escaping @Sendable (ToolArguments) async throws -> MCPToolResult
    ) -> MCPTool {
        MCPTool(
            name: name,
            description: description,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map(MCPValue.string)),
                "additionalProperties": .bool(false),
            ]),
            annotations: MCPToolAnnotations(
                readOnlyHint: readOnly, destructiveHint: readOnly == true ? nil : destructive)
        ) { raw in
            // Before the tool runs: `create_server` binds the conversation to another server.
            let serverID = context.binding.current.serverID
            let result: MCPToolResult
            do {
                result = try await run(try ToolArguments(raw))
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                result = MCPToolResult(text: context.errorMessage(for: error), isError: true)
            }
            // Also after a failure: moving several files can stop halfway. A deleted server has no files to list.
            if readOnly != true, name != "delete_server", let serverID { await context.onFilesChanged(serverID) }
            return result
        }
    }

    private static func string(_ description: String) -> MCPValue {
        .object(["type": .string("string"), "description": .string(description)])
    }

    private static func integer(_ description: String, minimum: Int, maximum: Int) -> MCPValue {
        .object([
            "type": .string("integer"), "description": .string(description), "minimum": .int(minimum),
            "maximum": .int(maximum),
        ])
    }

    private static func stringMap(_ description: String) -> MCPValue {
        .object([
            "type": .string("object"), "description": .string(description),
            "additionalProperties": .object(["type": .string("string")]),
        ])
    }
}
