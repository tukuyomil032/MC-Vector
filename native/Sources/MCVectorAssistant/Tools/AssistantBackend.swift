// SPDX-License-Identifier: GPL-3.0-or-later
// swiftlint:disable cyclomatic_complexity
// The management tool dispatch is one switch over the tool names by design.

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore

/// What the assistant's tools and previews need from the MC-Vector core. The live
/// implementation forwards to `CoreClient`; tests substitute a fake with no server and no network.
protocol AssistantBackend: Sendable {
    func management(_ name: String, id: String, arguments: ToolArguments) async throws -> MCPValue
    func pluginVersions(project: PluginProject, software: String) async throws -> [PluginVersionRecord]
    func pluginUpdates(id: String) async throws -> [InstalledPlugin]
    func serverProfile(id: String) async throws -> ServerProfile
    func serverProperties(id: String) async throws -> [PropertyEntry]
    func saveServerProperties(id: String, updates: [PropertyUpdate]) async throws -> SavePropertiesResult
    func readText(id: String, relative: String) async throws -> TextDocumentInfo
    func writeText(id: String, relative: String, document: TextDocumentInfo) async throws

    func pluginSupport(software: String) -> PluginServerSupport
    func searchPlugins(_ input: PluginSearchInput) async throws -> PluginSearchPage
    func pluginProjectRecord(project: PluginProject) async throws -> PluginProjectRecord
    func installedPlugins(id: String) async throws -> [InstalledPlugin]
    func preparePluginInstall(id: String, project: PluginProject, versionID: String?) async throws
        -> PluginInstallPreview
    func executePluginInstall(token: String, confirmedDependencyIDs: [String]) async throws -> PluginInstallResult
    func uninstallPlugin(id: String, fileName: String) async throws

    func sendCommand(id: String, command: String) async throws

    func softwareOptions() -> [SoftwareOption]
    func isValidServerName(_ name: String) -> Bool
    func createServer(_ input: NewServerInput) async throws -> CreatedServerInfo
}

/// The assistant's view of the core: `CoreClient`, call for call.
struct CoreBackend: AssistantBackend {
    /// Shared by every `CoreBackend`: the approval card's preview (which makes the plan) and the
    /// tool that runs it hold different backends, and a plan kept per backend was never found.
    var upgradePlans: AssistantUpgradePlans { AssistantUpgradePlans.shared }
    func serverProfile(id: String) async throws -> ServerProfile {
        let servers = try await CoreClient.servers()
        guard let server = servers.first(where: { $0.id == id }) else {
            throw CoreError(code: "server.not_found", message: "No server with this id exists.", retryable: false)
        }
        return server
    }

    func serverProperties(id: String) async throws -> [PropertyEntry] {
        try await CoreClient.serverProperties(serverID: id).entries
    }

    func saveServerProperties(id: String, updates: [PropertyUpdate]) async throws -> SavePropertiesResult {
        try await CoreClient.saveServerProperties(serverID: id, updates: updates)
    }

    func readText(id: String, relative: String) async throws -> TextDocumentInfo {
        try await CoreClient.readTextDocument(serverID: id, relative: relative)
    }

    func writeText(id: String, relative: String, document: TextDocumentInfo) async throws {
        try await CoreClient.writeTextDocument(serverID: id, relative: relative, document: document)
    }

    func pluginSupport(software: String) -> PluginServerSupport {
        CoreClient.pluginSupport(software: software)
    }

    func searchPlugins(_ input: PluginSearchInput) async throws -> PluginSearchPage {
        try await CoreClient.searchPlugins(input)
    }

    func installedPlugins(id: String) async throws -> [InstalledPlugin] {
        try await CoreClient.installedPlugins(serverID: id)
    }

    func preparePluginInstall(id: String, project: PluginProject, versionID: String?) async throws
        -> PluginInstallPreview
    {
        try await CoreClient.preparePluginInstall(serverID: id, project: project, versionID: versionID)
    }

    func executePluginInstall(token: String, confirmedDependencyIDs: [String]) async throws -> PluginInstallResult {
        try await CoreClient.executePluginInstall(token: token, confirmedDependencyIDs: confirmedDependencyIDs).value()
    }

    func uninstallPlugin(id: String, fileName: String) async throws {
        try await CoreClient.uninstallPlugin(serverID: id, fileName: fileName)
    }

    func sendCommand(id: String, command: String) async throws {
        try await CoreClient.sendCommand(id: id, command: command)
    }

    func softwareOptions() -> [SoftwareOption] {
        CoreClient.softwareOptions()
    }

    /// The software name as the core spells it ("paper" → "Paper"): an AI writes it in any
    /// case, and the core compares exactly, so "paper" read as an invalid upgrade request.
    func canonicalSoftware(_ name: String?) -> String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return softwareOptions().first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.name ?? name
    }

    func isValidServerName(_ name: String) -> Bool {
        CoreClient.isValidServerName(name)
    }

    func createServer(_ input: NewServerInput) async throws -> CreatedServerInfo {
        try await CoreClient.createServer(input) { _ in }
    }
}

extension CoreBackend {
    func pluginUpdates(id: String) async throws -> [InstalledPlugin] {
        try await CoreClient.installedPlugins(serverID: id, checkUpdates: true)
    }
    func pluginVersions(project: PluginProject, software: String) async throws -> [PluginVersionRecord] {
        try await CoreClient.pluginVersions(project: project, software: software)
    }
    func pluginProjectRecord(project: PluginProject) async throws -> PluginProjectRecord {
        try await CoreClient.pluginProjectRecord(project: project)
    }

    func management(_ name: String, id: String, arguments args: ToolArguments) async throws -> MCPValue {
        switch name {
        case "list_players": return toolValue(try await CoreClient.playerLists(serverID: id))
        case "update_player_list":
            let lists: [String: PlayerListKind] = [
                "whitelist": .whitelist, "ops": .ops, "banned_players": .bannedPlayers, "banned_ips": .bannedIps,
            ]
            guard let list = lists[try args.string("list")] else { throw ToolArgumentError("Unknown player list.") }
            let action = try args.string("action")
            guard ["add", "remove"].contains(action) else { throw ToolArgumentError("Unknown player list action.") }
            return toolValue(
                try await CoreClient.mutatePlayerList(
                    serverID: id, list: list, action: action == "add" ? .add : .remove, value: args.string("value")))
        case "list_backups": return toolValue(try await CoreClient.backups(serverID: id))
        case "create_backup":
            let running = try await serverProfile(id: id).status == "running"
            return toolValue(
                try await CoreClient.createBackup(
                    serverID: id, backupName: args.optionalString("name"), stopRunningServer: running
                ).value())
        case "restore_backup":
            try await CoreClient.restoreBackup(serverID: id, backupName: args.string("name"))
            return .bool(true)
        case "get_server_settings": return toolValue(try await CoreClient.serverSettings(serverID: id))
        case "update_server_settings":
            let current = try await CoreClient.serverSettings(serverID: id)
            return toolValue(
                try await CoreClient.updateServerSettings(
                    serverID: id, settings: settingsUpdate(current, changes: args.scalarMap("changes"))))
        case "list_server_versions":
            return toolValue(
                try await CoreClient.serverJarUpgradeCandidates(
                    serverID: id, targetSoftware: canonicalSoftware(args.optionalString("software"))))
        case "estimate_backup_duration":
            let history = try await CoreClient.backups(serverID: id)
            return toolValue(
                CoreClient.estimateBackupDuration(targetBytes: history.first?.totalBytes ?? 0, history: history))
        case "prepare_server_upgrade":
            let plan = try await CoreClient.prepareServerJarUpgrade(
                serverID: id, targetVersion: args.optionalString("version"),
                targetSoftware: canonicalSoftware(args.optionalString("software")))
            try await upgradePlans.store(plan.planId, serverID: id, arguments: args.json)
            return toolValue(plan)
        case "upgrade_server":
            // The plan the approval card's preview made. When it could not make one, prepare it
            // now: its error (an unavailable version, say) is the real reason, where "approve the
            // preview first" told the AI nothing it could act on.
            let stored = try await upgradePlans.take(serverID: id, arguments: args.json)
            let planID: String
            if let stored {
                planID = stored
            } else {
                planID = try await CoreClient.prepareServerJarUpgrade(
                    serverID: id, targetVersion: args.optionalString("version"),
                    targetSoftware: canonicalSoftware(args.optionalString("software"))
                ).planId
            }
            return toolValue(try await CoreClient.executeServerJarUpgrade(planID: planID).value())
        case "update_plugins": return toolValue(try await CoreClient.bulkUpdatePlugins(serverID: id).value())
        case "toggle_plugin":
            return .string(try await CoreClient.toggleInstalledPlugin(serverID: id, fileName: args.string("file_name")))
        case "list_files":
            return toolValue(try await CoreClient.listFiles(serverID: id, relative: args.optionalString("path") ?? ""))
        case "create_file_entry":
            try await CoreClient.createFileEntry(
                serverID: id, parent: args.string("parent"), name: args.string("name"),
                isDirectory: args.bool("directory"))
            return .bool(true)
        case "move_files":
            try await CoreClient.moveFileEntries(
                serverID: id, entries: args.strings("entries"), destination: args.string("destination"))
            return .bool(true)
        case "rename_file":
            try await CoreClient.renameFileEntry(
                serverID: id, relative: args.string("path"), newName: args.string("new_name"))
            return .bool(true)
        case "trash_files":
            let urls = try args.strings("entries").map { try CoreClient.fileEntryURL(serverID: id, relative: $0) }
            for url in urls { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
            return .bool(true)
        case "clone_server": return toolValue(try await CoreClient.cloneServer(id: id, name: args.string("name")))
        case "delete_server": return .bool(try await CoreClient.deleteServer(id: id))
        default: throw ToolArgumentError("Unknown management tool.")
        }
    }
}

func settingsUpdate(_ current: ServerSettings, changes: [String: String]) throws -> ServerSettingsUpdate {
    let allowed: Set<String> = [
        "memory_mb", "port", "java_path", "jvm_args", "auto_restart_on_crash", "max_auto_restarts",
        "auto_restart_delay_sec",
        "auto_backup_enabled", "auto_backup_interval_min", "notify_on_crash", "notify_on_start", "notify_on_high_cpu",
        "notify_high_cpu_threshold",
    ]
    guard Set(changes.keys).isSubset(of: allowed) else {
        throw ToolArgumentError("Unknown setting. Software and version changes must use upgrade_server.")
    }
    func number<T: FixedWidthInteger>(_ key: String, _ original: T) throws -> T {
        guard let raw = changes[key] else { return original }
        guard let value = T(raw), value > 0 else { throw ToolArgumentError("Invalid value for \(key).") }
        return value
    }
    func flag(_ key: String, _ original: Bool) throws -> Bool {
        guard let raw = changes[key] else { return original }
        guard let value = Bool(raw) else { throw ToolArgumentError("Invalid boolean for \(key).") }
        return value
    }
    return ServerSettingsUpdate(
        name: current.name,
        profileName: current.profileName,
        groupName: current.groupName,
        software: current.software,
        version: current.version,
        memoryMb: try number("memory_mb", current.memoryMb),
        port: try number("port", current.port),
        javaPath: changes["java_path"].map { $0.isEmpty ? nil : $0 } ?? current.javaPath,
        jvmArgs: changes["jvm_args"] ?? current.jvmArgs,
        autoRestartOnCrash: try flag("auto_restart_on_crash", current.autoRestartOnCrash),
        maxAutoRestarts: try number("max_auto_restarts", current.maxAutoRestarts),
        autoRestartDelaySec: try number("auto_restart_delay_sec", current.autoRestartDelaySec),
        autoBackupEnabled: try flag("auto_backup_enabled", current.autoBackupEnabled),
        autoBackupIntervalMin: try number("auto_backup_interval_min", current.autoBackupIntervalMin),
        autoBackupScheduleType: current.autoBackupScheduleType,
        autoBackupTime: current.autoBackupTime,
        autoBackupWeekday: current.autoBackupWeekday,
        autoBackupRetainCount: current.autoBackupRetainCount,
        autoBackupRetainDays: current.autoBackupRetainDays,
        backupRestartAfterSafeBackup: current.backupRestartAfterSafeBackup,
        notifyOnCrash: try flag("notify_on_crash", current.notifyOnCrash),
        notifyOnStart: try flag("notify_on_start", current.notifyOnStart),
        notifyOnHighCpu: try flag("notify_on_high_cpu", current.notifyOnHighCpu),
        notifyHighCpuThreshold: try number("notify_high_cpu_threshold", current.notifyHighCpuThreshold))
}

/// Plans are scoped to the live backend/session and consumed only for the approved arguments.
actor AssistantUpgradePlans {
    static let shared = AssistantUpgradePlans()
    private var plans: [String: String] = [:]
    private func key(_ serverID: String, _ arguments: JSONValue) throws -> String {
        func foundation(_ value: JSONValue) -> Any {
            switch value {
            case .null: NSNull()
            case .bool(let value): value
            case .int(let value): value
            case .double(let value): value
            case .string(let value): value
            case .array(let values): values.map(foundation)
            case .object(let values): values.mapValues(foundation)
            }
        }
        let data = try JSONSerialization.data(
            withJSONObject: foundation(arguments), options: [.sortedKeys, .fragmentsAllowed])
        return serverID + ":" + String(decoding: data, as: UTF8.self)
    }
    func store(_ planID: String, serverID: String, arguments: JSONValue) throws {
        plans[try key(serverID, arguments)] = planID
    }
    func take(serverID: String, arguments: JSONValue) throws -> String? {
        plans.removeValue(forKey: try key(serverID, arguments))
    }
}
