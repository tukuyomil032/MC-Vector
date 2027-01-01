// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore

@testable import MCVector

/// Values the tests build without the core.
enum Fixtures {
    static func server(
        _ id: String, name: String? = nil, software: String = "Paper", version: String = "1.21.10",
        status: String = "offline", port: Int64? = 25565, memoryMb: UInt64? = 2048, groupName: String? = nil,
        notifyOnCrash: Bool = true, notifyOnStart: Bool = false, autoRestart: AutoRestart? = nil
    ) -> ServerProfile {
        ServerProfile(
            id: id, name: name ?? "Server \(id)", profileName: nil, groupName: groupName, version: version,
            software: software, port: port, memoryMb: memoryMb, path: "/servers/\(id)", status: status,
            javaPath: nil, unavailableReason: nil, notifyOnHighCpu: false, notifyHighCpuThreshold: nil,
            notifyOnCrash: notifyOnCrash, notifyOnStart: notifyOnStart, autoRestart: autoRestart)
    }

    static func row(
        _ name: String, directory: Bool = false, size: UInt64 = 0, modified: UInt64 = 1_700_000_000,
        created: UInt64? = nil, children: UInt32? = nil
    ) -> FileEntry {
        FileEntry(
            FileItem(
                name: name, isDirectory: directory, size: size, modified: modified, created: created,
                childCount: children))
    }
}
