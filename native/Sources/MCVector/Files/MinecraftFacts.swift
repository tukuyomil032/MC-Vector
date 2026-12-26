// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore

/// What the Files view knows about Minecraft's own files: a world folder's
/// level.dat, a region file's chunk count, or how many tags an NBT file holds.
enum MinecraftFacts: Equatable {
    case world(WorldInfo)
    case regionChunks(UInt32)
    case nbtTags(Int)

    /// Nil for anything else, or when the file cannot be read.
    @MainActor
    static func load(serverID: String, relative: String, row: FileEntry) async -> MinecraftFacts? {
        if row.isDirectory {
            // `try?` flattens "no level.dat" (nil) and "unreadable" into nil.
            guard let world = try? await CoreClient.readWorldInfo(serverID: serverID, relative: relative) else {
                return nil
            }
            return .world(world)
        }
        let ext = (row.name as NSString).pathExtension.lowercased()
        if ext == "mca" || ext == "mcr" {
            return (try? await CoreClient.countRegionChunks(serverID: serverID, relative: relative))
                .map(MinecraftFacts.regionChunks)
        }
        if FileKind.isNbt(row.name) {
            return (try? await CoreClient.readNbtTree(serverID: serverID, relative: relative))
                .map { .nbtTags(max(0, $0.nodes.count - 1)) }
        }
        return nil
    }

    /// These facts as the Files view's information shows them.
    var filesFacts: [FilesFact] {
        let locale = Locale(identifier: L10n.language)
        func fact(_ key: String, _ value: String?) -> FilesFact? {
            value.map { FilesFact(title: L10n.t(key), value: $0) }
        }
        switch self {
        case .world(let world):
            let lastPlayed = world.lastPlayed.flatMap { milliseconds -> String? in
                guard milliseconds > 0 else { return nil }
                return Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
                    .formatted(
                        .dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute().locale(locale))
            }
            return [
                fact("native.world.name", world.levelName),
                fact("native.world.seed", world.seed.map { String($0) }),
                fact("native.world.version", world.versionName),
                fact("native.world.gameMode", world.gameType.flatMap { NbtKind.gameMode(Int($0)) }),
                fact("native.world.hardcore", world.hardcore.map { L10n.t($0 ? "native.nbt.yes" : "native.nbt.no") }),
                fact("native.world.lastPlayed", lastPlayed),
            ].compactMap(\.self)
        case .regionChunks(let count):
            return [fact("native.files.chunks", count.formatted(.number.locale(locale)))].compactMap(\.self)
        case .nbtTags(let count):
            return [fact("native.files.nbtTags", count.formatted(.number.locale(locale)))].compactMap(\.self)
        }
    }
}
