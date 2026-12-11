// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Added Codable approval previews, structured file/version changes, plugin version choices, and backup metadata. Not the original Droppy Code.

public struct PreviewFileChange: Codable, Equatable, Sendable {
    public let path: String
    public let before: String
    public let after: String
    public let summary: String
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(
        path: String, before: String, after: String, summary: String, offersBackupFirst: Bool = false,
        danger: Bool = false
    ) {
        self.path = path
        self.before = before
        self.after = after
        self.summary = summary
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewPluginDependency: Codable, Equatable, Sendable {
    public let name: String
    public let required: Bool

    public init(name: String, required: Bool) {
        self.name = name
        self.required = required
    }
}

public struct PreviewPluginVersion: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let gameVersions: [String]
    public let loaders: [String]
    public let published: String?
    public let compatible: Bool

    public init(
        id: String, name: String, gameVersions: [String], loaders: [String], published: String?, compatible: Bool
    ) {
        self.id = id
        self.name = name
        self.gameVersions = gameVersions
        self.loaders = loaders
        self.published = published
        self.compatible = compatible
    }
}

public struct PreviewPlugin: Codable, Equatable, Sendable {
    public let action: String
    public let name: String
    public let version: String
    public let source: String
    public let projectURL: String
    public let downloadURL: String
    public let destination: String
    public let gameVersions: [String]
    public let description: String
    public let iconURL: String
    public let downloads: Int
    public let dependencies: [PreviewPluginDependency]
    public let versions: [PreviewPluginVersion]
    public let selectedVersionID: String?
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(
        action: String,
        name: String,
        version: String,
        source: String,
        projectURL: String,
        downloadURL: String,
        destination: String,
        gameVersions: [String],
        description: String,
        iconURL: String,
        downloads: Int,
        dependencies: [PreviewPluginDependency],
        versions: [PreviewPluginVersion] = [],
        selectedVersionID: String? = nil,
        offersBackupFirst: Bool = false,
        danger: Bool = false
    ) {
        self.action = action
        self.name = name
        self.version = version
        self.source = source
        self.projectURL = projectURL
        self.downloadURL = downloadURL
        self.destination = destination
        self.gameVersions = gameVersions
        self.description = description
        self.iconURL = iconURL
        self.downloads = downloads
        self.dependencies = dependencies
        self.versions = versions
        self.selectedVersionID = selectedVersionID
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewServerControl: Codable, Equatable, Sendable {
    public let action: String
    public let onlinePlayers: Int
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(action: String, onlinePlayers: Int, offersBackupFirst: Bool = false, danger: Bool = false) {
        self.action = action
        self.onlinePlayers = onlinePlayers
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

/// A server the assistant asks to create (the `create_server` tool).
public struct PreviewServerCreation: Codable, Equatable, Sendable {
    public let name: String
    public let software: String
    public let version: String
    public let memoryMB: Int
    public let port: Int
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(
        name: String, software: String, version: String, memoryMB: Int, port: Int, offersBackupFirst: Bool = false,
        danger: Bool = false
    ) {
        self.name = name
        self.software = software
        self.version = version
        self.memoryMB = memoryMB
        self.port = port
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewChangeRow: Codable, Equatable, Sendable {
    public let label: String
    public let before: String?
    public let after: String?

    public init(label: String, before: String? = nil, after: String? = nil) {
        self.label = label
        self.before = before
        self.after = after
    }
}

public struct PreviewChanges: Codable, Equatable, Sendable {
    public let title: String
    public let rows: [PreviewChangeRow]
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(title: String, rows: [PreviewChangeRow], offersBackupFirst: Bool = false, danger: Bool = false) {
        self.title = title
        self.rows = rows
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewFileEntry: Codable, Equatable, Sendable {
    public let path: String
    public let isDirectory: Bool
    public let bytes: Int?

    public init(path: String, isDirectory: Bool, bytes: Int? = nil) {
        self.path = path
        self.isDirectory = isDirectory
        self.bytes = bytes
    }
}

public struct PreviewFiles: Codable, Equatable, Sendable {
    public let title: String
    public let entries: [PreviewFileEntry]
    public let totalBytes: Int
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(
        title: String, entries: [PreviewFileEntry], totalBytes: Int, offersBackupFirst: Bool = false,
        danger: Bool = false
    ) {
        self.title = title
        self.entries = entries
        self.totalBytes = totalBytes
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewVersionChange: Codable, Equatable, Sendable {
    public let softwareBefore: String
    public let softwareAfter: String
    public let versionBefore: String
    public let versionAfter: String
    public let requiredJava: String?
    public let warnings: [String]
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(
        softwareBefore: String,
        softwareAfter: String,
        versionBefore: String,
        versionAfter: String,
        requiredJava: String? = nil,
        warnings: [String] = [],
        offersBackupFirst: Bool = false,
        danger: Bool = false
    ) {
        self.softwareBefore = softwareBefore
        self.softwareAfter = softwareAfter
        self.versionBefore = versionBefore
        self.versionAfter = versionAfter
        self.requiredJava = requiredJava
        self.warnings = warnings
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public struct PreviewCommand: Codable, Equatable, Sendable {
    public let command: String
    public let offersBackupFirst: Bool
    public let danger: Bool

    public init(command: String, offersBackupFirst: Bool = false, danger: Bool = false) {
        self.command = command
        self.offersBackupFirst = offersBackupFirst
        self.danger = danger
    }
}

public typealias FileChangePreview = PreviewFileChange
public typealias PluginPreview = PreviewPlugin
public typealias ServerControlPreview = PreviewServerControl
public typealias PluginPreviewVersion = PreviewPluginVersion

public protocol ApprovalPreviewProvider: Sendable {
    func preview(toolName: String, arguments: JSONValue) async -> ApprovalPreview?
    func pluginPreview(toolName: String, arguments: JSONValue) async -> PluginPreview?
}

extension ApprovalPreviewProvider {
    public func pluginPreview(toolName: String, arguments: JSONValue) async -> PluginPreview? { nil }
}

/// Typed interpretation of the opaque preview object attached to an MCP approval.
public enum ApprovalPreview: Codable, Equatable, Sendable {
    case fileChange(PreviewFileChange)
    case plugin(PreviewPlugin)
    case serverControl(PreviewServerControl)
    case command(String)
    case commandPreview(PreviewCommand)
    case serverCreation(PreviewServerCreation)
    case changes(PreviewChanges)
    case files(PreviewFiles)
    case versionChange(PreviewVersionChange)

    public var offersBackupFirst: Bool {
        switch self {
        case .fileChange(let preview): preview.offersBackupFirst
        case .plugin(let preview): preview.offersBackupFirst
        case .serverControl(let preview): preview.offersBackupFirst
        case .command: false
        case .commandPreview(let preview): preview.offersBackupFirst
        case .serverCreation(let preview): preview.offersBackupFirst
        case .changes(let preview): preview.offersBackupFirst
        case .files(let preview): preview.offersBackupFirst
        case .versionChange(let preview): preview.offersBackupFirst
        }
    }

    public var danger: Bool {
        switch self {
        case .fileChange(let preview): preview.danger
        case .plugin(let preview): preview.danger
        case .serverControl(let preview): preview.danger
        case .command: false
        case .commandPreview(let preview): preview.danger
        case .serverCreation(let preview): preview.danger
        case .changes(let preview): preview.danger
        case .files(let preview): preview.danger
        case .versionChange(let preview): preview.danger
        }
    }

    /// The interoperable JSON form used in MCP structured content and provider previews.
    public var json: JSONValue {
        switch self {
        case .fileChange(let preview):
            return .object([
                "kind": .string("fileChange"),
                "path": .string(preview.path),
                "before": .string(preview.before),
                "after": .string(preview.after),
                "summary": .string(preview.summary),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .plugin(let preview):
            var fields: [String: JSONValue] = [
                "kind": .string("plugin"),
                "action": .string(preview.action),
                "name": .string(preview.name),
                "version": .string(preview.version),
                "source": .string(preview.source),
                "projectURL": .string(preview.projectURL),
                "downloadURL": .string(preview.downloadURL),
                "destination": .string(preview.destination),
                "gameVersions": .array(preview.gameVersions.map(JSONValue.string)),
                "description": .string(preview.description),
                "iconURL": .string(preview.iconURL),
                "downloads": .int(preview.downloads),
                "dependencies": .array(
                    preview.dependencies.map { dependency in
                        .object(["name": .string(dependency.name), "required": .bool(dependency.required)])
                    }),
                "versions": .array(
                    preview.versions.map { version in
                        var fields: [String: JSONValue] = [
                            "id": .string(version.id),
                            "name": .string(version.name),
                            "gameVersions": .array(version.gameVersions.map(JSONValue.string)),
                            "loaders": .array(version.loaders.map(JSONValue.string)),
                            "compatible": .bool(version.compatible),
                        ]
                        if let published = version.published { fields["published"] = .string(published) }
                        return .object(fields)
                    }),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ]
            if let selectedVersionID = preview.selectedVersionID {
                fields["selectedVersionID"] = .string(selectedVersionID)
            }
            return .object(fields)
        case .serverControl(let preview):
            return .object([
                "kind": .string("serverControl"),
                "action": .string(preview.action),
                "onlinePlayers": .int(preview.onlinePlayers),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .command(let command):
            return .object(["kind": .string("command"), "command": .string(command)])
        case .commandPreview(let preview):
            return .object([
                "kind": .string("command"),
                "command": .string(preview.command),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .serverCreation(let preview):
            return .object([
                "kind": .string("serverCreation"),
                "name": .string(preview.name),
                "software": .string(preview.software),
                "version": .string(preview.version),
                "memoryMB": .int(preview.memoryMB),
                "port": .int(preview.port),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .changes(let preview):
            return .object([
                "kind": .string("changes"),
                "title": .string(preview.title),
                "rows": .array(
                    preview.rows.map { row in
                        var fields: [String: JSONValue] = ["label": .string(row.label)]
                        if let before = row.before { fields["before"] = .string(before) }
                        if let after = row.after { fields["after"] = .string(after) }
                        return .object(fields)
                    }),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .files(let preview):
            return .object([
                "kind": .string("files"),
                "title": .string(preview.title),
                "entries": .array(
                    preview.entries.map { entry in
                        var fields: [String: JSONValue] = [
                            "path": .string(entry.path),
                            "isDirectory": .bool(entry.isDirectory),
                        ]
                        if let bytes = entry.bytes { fields["bytes"] = .int(bytes) }
                        return .object(fields)
                    }),
                "totalBytes": .int(preview.totalBytes),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ])
        case .versionChange(let preview):
            var fields: [String: JSONValue] = [
                "kind": .string("versionChange"),
                "softwareBefore": .string(preview.softwareBefore),
                "softwareAfter": .string(preview.softwareAfter),
                "versionBefore": .string(preview.versionBefore),
                "versionAfter": .string(preview.versionAfter),
                "warnings": .array(preview.warnings.map(JSONValue.string)),
                "offersBackupFirst": .bool(preview.offersBackupFirst),
                "danger": .bool(preview.danger),
            ]
            if let requiredJava = preview.requiredJava { fields["requiredJava"] = .string(requiredJava) }
            return .object(fields)
        }
    }

    public init?(json: JSONValue) {
        guard let kind = json["kind"]?.string else { return nil }
        switch kind {
        case "fileChange":
            guard let before = json["before"]?.string,
                let after = json["after"]?.string
            else { return nil }
            let path = json["path"]?.string ?? "server.properties"
            let summary = json["summary"]?.string ?? "Update server properties"
            let components = path.split(separator: "/", omittingEmptySubsequences: false)
            guard !path.isEmpty, !path.hasPrefix("/"), !path.hasPrefix("~"), !path.contains("\\"), !path.contains(":"),
                !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
            else { return nil }
            self = .fileChange(
                PreviewFileChange(
                    path: path, before: before, after: after, summary: summary,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "plugin":
            guard let action = json["action"]?.string,
                let name = json["name"]?.string,
                let version = json["version"]?.string,
                let source = json["source"]?.string,
                let projectURL = json["projectURL"]?.string,
                let downloadURL = json["downloadURL"]?.string,
                let destination = json["destination"]?.string,
                let rawGameVersions = json["gameVersions"]?.array,
                let description = json["description"]?.string,
                let iconURL = json["iconURL"]?.string,
                let downloads = json["downloads"]?.int,
                let rawDependencies = json["dependencies"]?.array
            else { return nil }
            let gameVersions = rawGameVersions.compactMap(\.string)
            let dependencies = rawDependencies.compactMap { value -> PreviewPluginDependency? in
                guard let name = value["name"]?.string, let required = value["required"]?.bool else { return nil }
                return PreviewPluginDependency(name: name, required: required)
            }
            let rawVersions = json["versions"]?.array ?? []
            let versions = rawVersions.compactMap { value -> PreviewPluginVersion? in
                guard let id = value["id"]?.string, !id.isEmpty,
                    let name = value["name"]?.string, !name.isEmpty,
                    let rawGameVersions = value["gameVersions"]?.array,
                    let rawLoaders = value["loaders"]?.array,
                    let compatible = value["compatible"]?.bool
                else { return nil }
                let gameVersions = rawGameVersions.compactMap(\.string)
                let loaders = rawLoaders.compactMap(\.string)
                guard gameVersions.count == rawGameVersions.count, loaders.count == rawLoaders.count else { return nil }
                return PreviewPluginVersion(
                    id: id,
                    name: name,
                    gameVersions: gameVersions,
                    loaders: loaders,
                    published: value["published"]?.string,
                    compatible: compatible
                )
            }
            guard gameVersions.count == rawGameVersions.count,
                dependencies.count == rawDependencies.count,
                versions.count == rawVersions.count,
                !action.isEmpty, !name.isEmpty, !version.isEmpty, !source.isEmpty,
                !projectURL.isEmpty, !downloadURL.isEmpty, !destination.isEmpty,
                !description.isEmpty, !iconURL.isEmpty, downloads >= 0
            else { return nil }
            self = .plugin(
                PreviewPlugin(
                    action: action,
                    name: name,
                    version: version,
                    source: source,
                    projectURL: projectURL,
                    downloadURL: downloadURL,
                    destination: destination,
                    gameVersions: gameVersions,
                    description: description,
                    iconURL: iconURL,
                    downloads: downloads,
                    dependencies: dependencies,
                    versions: versions,
                    selectedVersionID: json["selectedVersionID"]?.string,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "serverControl":
            guard let action = json["action"]?.string,
                let onlinePlayers = json["onlinePlayers"]?.int,
                ["start", "stop", "restart"].contains(action), onlinePlayers >= 0
            else { return nil }
            self = .serverControl(
                PreviewServerControl(
                    action: action,
                    onlinePlayers: onlinePlayers,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "command":
            guard let command = json["command"]?.string, !command.isEmpty else { return nil }
            if json["danger"] != nil || json["offersBackupFirst"] != nil {
                self = .commandPreview(
                    PreviewCommand(
                        command: command,
                        offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                        danger: json["danger"]?.bool ?? false
                    ))
            } else {
                self = .command(command)
            }
        case "serverCreation":
            guard let name = json["name"]?.string, !name.isEmpty,
                let software = json["software"]?.string, !software.isEmpty,
                let version = json["version"]?.string,
                let memoryMB = json["memoryMB"]?.int, memoryMB > 0,
                let port = json["port"]?.int, (1...65535).contains(port)
            else { return nil }
            self = .serverCreation(
                PreviewServerCreation(
                    name: name, software: software, version: version, memoryMB: memoryMB, port: port,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "changes":
            guard let title = json["title"]?.string, !title.isEmpty,
                let rawRows = json["rows"]?.array
            else { return nil }
            let rows = rawRows.compactMap { row -> PreviewChangeRow? in
                guard let label = row["label"]?.string, !label.isEmpty else { return nil }
                if case .string = row["before"] {} else if row["before"] != nil { return nil }
                if case .string = row["after"] {} else if row["after"] != nil { return nil }
                return PreviewChangeRow(label: label, before: row["before"]?.string, after: row["after"]?.string)
            }
            guard rows.count == rawRows.count else { return nil }
            self = .changes(
                PreviewChanges(
                    title: title,
                    rows: rows,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "files":
            guard let title = json["title"]?.string, !title.isEmpty,
                let rawEntries = json["entries"]?.array,
                let totalBytes = json["totalBytes"]?.int, totalBytes >= 0
            else { return nil }
            let entries = rawEntries.compactMap { entry -> PreviewFileEntry? in
                guard let path = entry["path"]?.string,
                    Self.isSafeRelativePath(path),
                    let isDirectory = entry["isDirectory"]?.bool
                else { return nil }
                let bytes = entry["bytes"]?.int
                guard bytes == nil || bytes! >= 0 else { return nil }
                return PreviewFileEntry(path: path, isDirectory: isDirectory, bytes: bytes)
            }
            guard entries.count == rawEntries.count else { return nil }
            self = .files(
                PreviewFiles(
                    title: title,
                    entries: entries,
                    totalBytes: totalBytes,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        case "versionChange":
            guard let softwareBefore = json["softwareBefore"]?.string,
                let softwareAfter = json["softwareAfter"]?.string,
                let versionBefore = json["versionBefore"]?.string,
                let versionAfter = json["versionAfter"]?.string,
                let rawWarnings = json["warnings"]?.array
            else { return nil }
            let warnings = rawWarnings.compactMap(\.string)
            guard warnings.count == rawWarnings.count else { return nil }
            self = .versionChange(
                PreviewVersionChange(
                    softwareBefore: softwareBefore,
                    softwareAfter: softwareAfter,
                    versionBefore: versionBefore,
                    versionAfter: versionAfter,
                    requiredJava: json["requiredJava"]?.string,
                    warnings: warnings,
                    offersBackupFirst: json["offersBackupFirst"]?.bool ?? false,
                    danger: json["danger"]?.bool ?? false
                ))
        default:
            return nil
        }
    }

    private static func isSafeRelativePath(_ path: String) -> Bool {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.isEmpty && !path.hasPrefix("/") && !path.hasPrefix("~") && !path.contains("\\")
            && !path.contains(":")
            && !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
    }
}
