// SPDX-License-Identifier: GPL-3.0-or-later
// swiftlint:disable cyclomatic_complexity function_body_length
// The approval preview builder is one switch over the tool names by design.

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore

/// Builds the approval card's preview for each MC-Vector tool call from the real arguments,
/// without changing anything:
///
/// - properties and config files: the current file text, and the text the call would leave
/// - plugins: the project's search metadata plus the core's installation plan. Preparing a plan
///   only resolves files and keeps a short-lived plan in memory; nothing is written or downloaded
///   until `install_plugin` runs.
/// - server control: the players now online, from the app's `ServerControl`
/// - commands: the normalized command
/// - server creation: the name, software, version, memory and port that would be used
///
/// A call whose arguments do not parse, or whose data cannot be read, has no preview (nil), and
/// the card falls back to the tool's name and input.
public struct MCVectorPreviewProvider: ApprovalPreviewProvider {
    let binding: ServerBinding
    let backend: any AssistantBackend
    let plugins: PluginRecordCache
    let localizer: MCVectorAssistantLocalizer

    init(
        binding: ServerBinding,
        backend: any AssistantBackend,
        plugins: PluginRecordCache,
        localizer: @escaping MCVectorAssistantLocalizer
    ) {
        self.binding = binding
        self.backend = backend
        self.plugins = plugins
        self.localizer = localizer
    }

    public func preview(toolName: String, arguments: JSONValue) async -> ApprovalPreview? {
        let name = AssistantToolPolicy.bareToolName(toolName)
        guard let args = try? ToolArguments(MCPValue(arguments)) else { return nil }
        do {
            switch name {
            case "update_server_properties": return try await propertiesPreview(args)
            case "write_config_file": return try await writePreview(args)
            case "install_plugin": return .plugin(try await installPreview(args))
            case "remove_plugin": return try await removePreview(args)
            case "start_server": return await controlPreview("start")
            case "stop_server": return await controlPreview("stop")
            case "restart_server": return await controlPreview("restart")
            case "send_command": return .command(try MCVectorTools.normalizedCommand(try args.string("command")))
            case "create_server": return try creationPreview(args)
            case "update_player_list", "create_backup", "restore_backup", "update_server_settings",
                "upgrade_server", "update_plugins", "toggle_plugin", "create_file_entry", "move_files",
                "rename_file", "trash_files", "clone_server", "delete_server":
                return try await managementPreview(name, arguments: arguments, args: args)
            default: return nil
            }
        } catch {
            return nil
        }
    }

    public func pluginPreview(toolName: String, arguments: JSONValue) async -> PluginPreview? {
        guard AssistantToolPolicy.bareToolName(toolName) == "install_plugin",
            let args = try? ToolArguments(MCPValue(arguments))
        else { return nil }
        return try? await installPreview(args)
    }

    // MARK: Files

    private func propertiesPreview(_ args: ToolArguments) async throws -> ApprovalPreview {
        let changes = try args.scalarMap("changes")
        try PropertiesText.validate(changes: changes)
        let serverID = try requireServerID()
        let before = try await backend.readText(id: serverID, relative: "server.properties").text
        let listed = changes.keys.sorted().map { "\($0)=\(changes[$0] ?? "")" }.joined(separator: ", ")
        return .fileChange(
            PreviewFileChange(
                path: "server.properties",
                before: before,
                after: PropertiesText.apply(changes, to: before),
                summary: localizer("native.assistant.preview.updateProperties", ["changes": listed])
            ))
    }

    private func writePreview(_ args: ToolArguments) async throws -> ApprovalPreview {
        let path = try ServerPath.validatedForWrite(try args.string("path"))
        let content = try args.string("content")
        let serverID = try requireServerID()
        var before = ""
        do {
            before = try await backend.readText(id: serverID, relative: path).text
        } catch let error as CoreError where ["files.not_text", "files.too_large"].contains(error.code) {
            // A file the editor cannot show would not be a faithful diff.
            throw error
        } catch {
            // The file does not exist yet: the whole content is new.
        }
        return .fileChange(
            PreviewFileChange(
                path: path,
                before: before,
                after: content,
                summary: localizer("native.assistant.preview.writeFile", ["path": path])
            ))
    }

    // MARK: Plugins

    private func installPreview(_ args: ToolArguments) async throws -> PreviewPlugin {
        let reference = try PluginReference.parse(id: try args.string("id"), source: try args.optionalString("source"))
        guard let project = reference.project else { throw ToolArgumentError("The plugin id is not valid.") }
        let serverID = try requireServerID()
        let profile = try await backend.serverProfile(id: serverID)
        let versions = try await backend.pluginVersions(project: project, software: profile.software)
        let record = await resolvePluginRecord(reference: reference, project: project, backend: backend, cache: plugins)
        let requestedVersion = try args.optionalString("version")
        let selectedVersion =
            requestedVersion.flatMap { requested in
                versions.first { $0.id == requested || $0.name == requested }
            } ?? versions.first { MCVectorTools.compatible($0, profile: profile, backend: backend) }
        let previewVersions = versions.map { version in
            PreviewPluginVersion(
                id: version.id,
                name: version.name,
                gameVersions: version.gameVersions,
                loaders: version.loaders,
                published: version.published,
                compatible: MCVectorTools.compatible(version, profile: profile, backend: backend)
            )
        }
        let projectURL = record?.projectUrl ?? ""
        return PreviewPlugin(
            action: "install",
            name: record?.name ?? selectedVersion?.name ?? reference.key,
            version: selectedVersion?.name ?? "",
            source: reference.source.displayName,
            projectURL: projectURL,
            downloadURL: projectURL,
            destination: backend.pluginSupport(software: profile.software).targetDirectory,
            gameVersions: selectedVersion?.gameVersions ?? record?.supportedVersions ?? [],
            description: record?.summary ?? "",
            iconURL: record?.iconUrl ?? "",
            downloads: Int(clamping: record?.downloads ?? 0),
            dependencies: [],
            versions: previewVersions,
            selectedVersionID: selectedVersion?.id,
            offersBackupFirst: true,
            danger: true
        )
    }

    private func removePreview(_ args: ToolArguments) async throws -> ApprovalPreview {
        let fileName = try ServerPath.validatedFileName(try args.string("file_name"))
        let serverID = try requireServerID()
        let installed = try await backend.installedPlugins(id: serverID)
        guard let plugin = installed.first(where: { $0.fileName == fileName }) else {
            throw ToolArgumentError("No installed plugin is named \(fileName).")
        }
        let profile = try await backend.serverProfile(id: serverID)
        let directory = backend.pluginSupport(software: profile.software).targetDirectory
        let source =
            plugin.origin.map { PluginReference(project: $0.project).source.displayName }
            ?? localizer("native.assistant.preview.localPlugin", [:])
        var baseName = fileName
        if baseName.lowercased().hasSuffix(".disabled") { baseName = String(baseName.dropLast(".disabled".count)) }
        if baseName.lowercased().hasSuffix(".jar") { baseName = String(baseName.dropLast(".jar".count)) }
        return .plugin(
            PreviewPlugin(
                action: "remove",
                name: baseName,
                version: plugin.origin?.version ?? "",
                source: source,
                projectURL: "",
                downloadURL: "",
                destination: "\(directory)/\(fileName)",
                gameVersions: [],
                description: "",
                iconURL: "",
                downloads: 0,
                dependencies: [],
                offersBackupFirst: true,
                danger: true
            ))
    }

    // MARK: Server

    private func controlPreview(_ action: String) async -> ApprovalPreview? {
        guard let control = binding.current.control else { return nil }
        let players = await control.onlinePlayers ?? 0
        return .serverControl(PreviewServerControl(action: action, onlinePlayers: players))
    }

    private func creationPreview(_ args: ToolArguments) throws -> ApprovalPreview {
        let request = try MCVectorTools.serverRequest(args, backend: backend)
        return .serverCreation(
            PreviewServerCreation(
                name: request.name, software: request.software, version: request.version,
                memoryMB: request.memoryMB, port: request.port
            ))
    }

    private func requireServerID() throws -> String {
        guard let serverID = binding.current.serverID else { throw ToolArgumentError("No server is selected.") }
        return serverID
    }
}

extension MCVectorPreviewProvider {
    private func managementPreview(_ name: String, arguments: JSONValue, args: ToolArguments) async throws
        -> ApprovalPreview?
    {
        let id = try requireServerID()
        try MCVectorTools.managementArguments(name, args)
        let title = localizer("native.assistant.tool." + name, [:])
        func display(_ value: MCPValue?) -> String? {
            guard let value, value != .null else { return nil }
            if let string = value.stringValue { return string }
            if let number = value.wholeNumber { return String(number) }
            if let flag = value.boolValue { return String(flag) }
            if let values = value.arrayValue { return values.compactMap(display).joined(separator: ", ") }
            return String(describing: value)
        }
        var rows: [JSONValue] = []
        func row(_ label: String, _ before: String?, _ after: String?) -> JSONValue {
            var data: [String: JSONValue] = ["label": .string(label)]
            if let before { data["before"] = .string(before) }
            if let after { data["after"] = .string(after) }
            return .object(data)
        }
        let danger = ["restore_backup", "upgrade_server", "trash_files", "delete_server"].contains(name)
        if name == "update_server_settings" {
            let current = try await backend.management(
                "get_server_settings", id: id, arguments: ToolArguments(.object([:])))
            for (key, value) in try args.scalarMap("changes").sorted(by: { $0.key < $1.key }) {
                let parts = key.split(separator: "_")
                let field =
                    String(parts.first ?? "")
                    + parts.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
                rows.append(row(key, display(current.objectValue?[field]), value))
            }
        } else if name == "trash_files" || name == "move_files" {
            var entries: [JSONValue] = []
            var total = 0
            for path in try args.strings("entries") {
                let valid = try ServerPath.validatedForWrite(path)
                let parent = (valid as NSString).deletingLastPathComponent
                let listing = try await backend.management(
                    "list_files", id: id, arguments: ToolArguments(.object(["path": .string(parent)])))
                guard
                    let item = listing.arrayValue?.first(where: {
                        $0.objectValue?["name"]?.stringValue == (valid as NSString).lastPathComponent
                    })?.objectValue
                else { return nil }
                let bytes = item["size"]?.wholeNumber ?? 0
                total += bytes
                entries.append(
                    .object([
                        "path": .string(valid), "isDirectory": .bool(item["isDirectory"]?.boolValue ?? false),
                        "bytes": .int(bytes),
                    ]))
                let destination = try args.optionalString("destination") ?? ""
                let moved =
                    destination.isEmpty
                    ? (valid as NSString).lastPathComponent : destination + "/" + (valid as NSString).lastPathComponent
                rows.append(row(valid, valid, name == "move_files" ? moved : nil))
            }
            if name == "trash_files" {
                return ApprovalPreview(
                    json: .object([
                        "kind": .string("files"), "title": .string(title), "entries": .array(entries),
                        "totalBytes": .int(total), "danger": .bool(true),
                    ]))
            }
        } else if name == "upgrade_server" {
            let profile = try await backend.serverProfile(id: id)
            let plan =
                try await backend.management("prepare_server_upgrade", id: id, arguments: args).objectValue ?? [:]
            var warnings: [String] = []
            if plan["downgrade"]?.boolValue == true {
                warnings.append(localizer("native.assistant.preview.downgrade", [:]))
            }
            if plan["verified"]?.boolValue == false {
                warnings.append(localizer("native.assistant.preview.unverified", [:]))
            }
            if plan["serverRunning"]?.boolValue == true {
                warnings.append(localizer("native.assistant.preview.stopRequired", [:]))
            }
            let major = plan["requiredJava"]?.objectValue?["major"]?.wholeNumber
            let java = major.map { "Java \($0)" } ?? ""
            let data: [String: JSONValue] = [
                "kind": .string("versionChange"), "softwareBefore": .string(profile.software),
                "softwareAfter": .string(plan["software"]?.stringValue ?? profile.software),
                "versionBefore": .string(profile.version),
                "versionAfter": .string(plan["targetVersion"]?.stringValue ?? ""),
                "requiredJava": .string(java), "warnings": .array(warnings.map(JSONValue.string)),
                "offersBackupFirst": .bool(true), "danger": .bool(true),
            ]
            return ApprovalPreview(json: .object(data))
        } else if name == "update_player_list" {
            let list = try args.string("list")
            let field = ["banned_players": "bannedPlayers", "banned_ips": "bannedIps"][list] ?? list
            let snapshot = try await backend.management("list_players", id: id, arguments: ToolArguments(.object([:])))
            let before = (snapshot.objectValue?[field]?.arrayValue ?? []).compactMap { entry in
                entry.objectValue?[list == "banned_ips" ? "ip" : "name"]?.stringValue
            }
            let value = try args.string("value")
            var after = before.filter { $0.caseInsensitiveCompare(value) != .orderedSame }
            if try args.string("action") == "add" { after.append(value) }
            rows.append(row(list, before.joined(separator: ", "), after.joined(separator: ", ")))
        } else if name == "rename_file" {
            let path = try ServerPath.validatedForWrite(args.string("path"))
            let parent = (path as NSString).deletingLastPathComponent
            let newName = try ServerPath.validatedFileName(args.string("new_name"))
            rows.append(row(path, path, parent.isEmpty ? newName : parent + "/" + newName))
        } else if name == "create_file_entry" {
            let parent = try args.string("parent")
            let file = try args.string("name")
            rows.append(row(title, nil, parent.isEmpty ? file : parent + "/" + file))
        } else if name == "clone_server" || name == "delete_server" {
            let profile = try await backend.serverProfile(id: id)
            rows.append(row(title, profile.name, name == "clone_server" ? try args.string("name") : nil))
        } else if name == "restore_backup" {
            let profile = try await backend.serverProfile(id: id)
            rows.append(row(profile.name, profile.version, try args.string("name")))
        } else if name == "update_plugins" {
            for plugin in try await backend.pluginUpdates(id: id) {
                if case .available(let version) = plugin.update {
                    rows.append(row(plugin.fileName, plugin.origin?.version, version))
                }
            }
        } else if name == "toggle_plugin" {
            let file = try args.string("file_name")
            guard let plugin = try await backend.installedPlugins(id: id).first(where: { $0.fileName == file }) else {
                return nil
            }
            rows.append(row(file, String(plugin.enabled), String(!plugin.enabled)))
        } else if name == "create_backup" {
            let estimate = try await backend.management("estimate_backup_duration", id: id, arguments: args)
            let duration = estimate.objectValue?["durationMs"]?.wholeNumber
            let durationText =
                duration.map {
                    localizer("native.assistant.preview.backupDuration", ["seconds": String(max(1, ($0 + 999) / 1000))])
                }
                ?? localizer("native.assistant.preview.backupDurationUnknown", [:])
            rows.append(row(localizer("native.assistant.preview.backupEstimate", [:]), nil, durationText))
            let profile = try await backend.serverProfile(id: id)
            let before =
                ["running", "stopped"].contains(profile.status)
                ? localizer("native.assistant.preview." + profile.status, [:]) : profile.status
            let after = profile.status == "running" ? localizer("native.assistant.preview.stopped", [:]) : before
            rows.append(row(localizer("native.assistant.preview.status", [:]), before, after))
        } else {
            for (key, value) in (MCPValue(arguments).objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
                rows.append(row(key, nil, display(value)))
            }
            if rows.isEmpty { rows.append(row(title, id, nil)) }
        }
        return ApprovalPreview(
            json: .object([
                "kind": .string("changes"), "title": .string(title), "rows": .array(rows),
                "offersBackupFirst": .bool(name == "restore_backup"), "danger": .bool(danger),
            ]))
    }
}
