// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// The plugin sites the assistant can search, by the names the tools use.
enum PluginSourceName: String, CaseIterable, Sendable {
    case modrinth
    case hangar
    case spigot

    init?(argument: String) {
        switch argument.trimmingCharacters(in: .whitespaces).lowercased() {
        case "modrinth": self = .modrinth
        case "hangar": self = .hangar
        case "spigot", "spigotmc", "spiget": self = .spigot
        default: return nil
        }
    }

    init(core: PluginSource) {
        switch core {
        case .modrinth: self = .modrinth
        case .hangar: self = .hangar
        case .spiget: self = .spigot
        }
    }

    var core: PluginSource {
        switch self {
        case .modrinth: .modrinth
        case .hangar: .hangar
        case .spigot: .spiget
        }
    }

    var displayName: String {
        switch self {
        case .modrinth: "Modrinth"
        case .hangar: "Hangar"
        case .spigot: "SpigotMC"
        }
    }
}

/// A plugin as the tools name it: `modrinth:<project id>`, `hangar:<owner>/<slug>` or
/// `spigot:<resource id>`. `search_plugins` returns these; `install_plugin` takes one back.
struct PluginReference: Equatable, Sendable {
    let source: PluginSourceName
    let key: String

    var id: String { "\(source.rawValue):\(key)" }

    init(source: PluginSourceName, key: String) {
        self.source = source
        self.key = key
    }

    init(project: PluginProject) {
        switch project {
        case .modrinth(let projectId): self.init(source: .modrinth, key: projectId)
        case .hangar(let owner, let slug): self.init(source: .hangar, key: "\(owner)/\(slug)")
        case .spiget(let resourceId): self.init(source: .spigot, key: String(resourceId))
        }
    }

    /// Reads `id`, which may carry its source as a prefix; a bare id needs `source`.
    static func parse(id: String, source: String?) throws -> PluginReference {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = try source.map { value -> PluginSourceName in
            guard let name = PluginSourceName(argument: value) else {
                throw ToolArgumentError("Unknown source '\(value)'. Use modrinth, hangar or spigot.")
            }
            return name
        }
        var resolved = named
        var key = trimmed
        if let colon = trimmed.firstIndex(of: ":"), let prefixed = PluginSourceName(argument: String(trimmed[..<colon]))
        {
            if let named, named != prefixed {
                throw ToolArgumentError("The id belongs to \(prefixed.displayName), not \(named.displayName).")
            }
            resolved = prefixed
            key = String(trimmed[trimmed.index(after: colon)...])
        }
        guard let resolved else {
            throw ToolArgumentError(
                "Pass the id exactly as search_plugins returned it (for example modrinth:abc123), or give the source.")
        }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-/")
        guard !key.isEmpty, key.unicodeScalars.allSatisfy(allowed.contains) else {
            throw ToolArgumentError("The plugin id '\(id)' is not valid.")
        }
        let reference = PluginReference(source: resolved, key: key)
        guard reference.project != nil else {
            throw ToolArgumentError("The plugin id '\(id)' is not valid for \(resolved.displayName).")
        }
        return reference
    }

    /// The core's project handle, nil when the key does not fit the source.
    var project: PluginProject? {
        switch source {
        case .modrinth:
            return key.contains("/") ? nil : .modrinth(projectId: key)
        case .hangar:
            let parts = key.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            return .hangar(owner: String(parts[0]), slug: String(parts[1]))
        case .spigot:
            return UInt64(key).map { .spiget(resourceId: $0) }
        }
    }
}

/// Project metadata the assistant has already seen or fetched for an approval preview.
actor PluginRecordCache {
    private var records: [String: PluginProjectRecord] = [:]
    private var order: [String] = []
    private let limit: Int

    init(limit: Int = 200) { self.limit = limit }

    func store(_ record: PluginProjectRecord) {
        let id = PluginReference(project: record.project).id
        if records.updateValue(record, forKey: id) == nil { order.append(id) }
        while order.count > limit {
            records.removeValue(forKey: order.removeFirst())
        }
    }

    func record(for reference: PluginReference) -> PluginProjectRecord? {
        records[reference.id]
    }
}

func resolvePluginRecord(
    reference: PluginReference,
    project: PluginProject,
    backend: any AssistantBackend,
    cache: PluginRecordCache
) async -> PluginProjectRecord? {
    if let record = await cache.record(for: reference) { return record }
    guard let record = try? await backend.pluginProjectRecord(project: project) else { return nil }
    await cache.store(record)
    return record
}
