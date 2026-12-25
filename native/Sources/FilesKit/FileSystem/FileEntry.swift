// SPDX-License-Identifier: MIT

import Foundation

/// One entry of a listed folder.
public struct FileEntry: Identifiable, Hashable, Sendable {
    public var name: String
    public var isDirectory: Bool
    /// The file's size in bytes. A folder's own size comes from
    /// `FileSystemProvider.folderSize(_:)`.
    public var size: UInt64
    public var modified: Date
    public var created: Date?
    /// Direct entries of a folder; nil for files or when unreadable.
    public var childCount: Int?

    public var id: String { name }
    public var isHidden: Bool { name.hasPrefix(".") }

    public init(
        name: String, isDirectory: Bool, size: UInt64 = 0, modified: Date, created: Date? = nil,
        childCount: Int? = nil
    ) {
        self.name = name
        self.isDirectory = isDirectory
        self.size = size
        self.modified = modified
        self.created = created
        self.childCount = childCount
    }

    /// Sort keys: names ignore case, and missing values sort first.
    package var sortName: String { name.lowercased() }
    package var sortCreated: Date { created ?? .distantPast }
    package var sortChildCount: Int { childCount ?? -1 }
}

/// What a folder's contents take up.
public struct FolderSize: Hashable, Sendable {
    public var bytes: UInt64
    /// False when the measurement stopped early or skipped unreadable parts.
    public var complete: Bool

    public init(bytes: UInt64, complete: Bool) {
        self.bytes = bytes
        self.complete = complete
    }
}
