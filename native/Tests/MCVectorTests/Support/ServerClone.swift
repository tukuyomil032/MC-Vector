// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// A stopped copy of a fixture server, made through the core. A test changes
/// the copy's files and registry entry instead of the fixture's, so tests run
/// side by side. The copy, and the backups made of it, are removed when the
/// body returns or throws.
@MainActor
enum ServerClone {
    /// Makes a copy of `source` (the no-EULA fixture server by default, which no
    /// other test starts), runs `body` with it, then removes it.
    static func with<T>(
        from source: String = TestCore.noEulaServerID,
        _ body: @MainActor (ServerProfile) async throws -> T
    ) async throws -> T {
        _ = try TestCore.dataDirectory()
        let name = "clone-\(UUID().uuidString.prefix(8).lowercased())"
        let clone = try await CoreClient.cloneServer(id: source, name: name)
        let result: T
        do {
            result = try await body(clone)
        } catch {
            await remove(clone)
            throw error
        }
        await remove(clone)
        return result
    }

    /// The copy's folder on disk.
    static func folder(of clone: ServerProfile) -> URL {
        URL(fileURLWithPath: clone.path, isDirectory: true)
    }

    private static func remove(_ clone: ServerProfile) async {
        for backup in (try? await CoreClient.backups(serverID: clone.id)) ?? [] {
            _ = try? await CoreClient.deleteBackup(serverID: clone.id, backupName: backup.name)
        }
        _ = try? await CoreClient.deleteServer(id: clone.id)
    }
}
