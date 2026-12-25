// SPDX-License-Identifier: MIT

import Foundation

/// Where the entries come from. A provider that only conforms to this protocol
/// is read-only; conform to `WritableFileSystem` and `ArchivingFileSystem` to
/// offer more.
///
/// Paths are relative to the provider's root, separated by "/", with no leading
/// slash. The empty string is the root itself. Methods throw `FilesError` when
/// the reason matters to the user; any other error is shown by its
/// `localizedDescription`.
public protocol FileSystemProvider: Sendable {
    /// Every entry of the folder, hidden ones included. The order does not matter.
    func list(_ folder: String) async throws -> [FileEntry]

    /// The size of everything inside the folder. May stop early and say so.
    func folderSize(_ folder: String) async throws -> FolderSize

    /// The entry's place on disk, whether or not it exists yet. Return nil when
    /// entries are not local files: the Trash, undo, Finder, sharing and
    /// Open With are then off. Throw when the path is not allowed.
    func localURL(_ path: String) throws -> URL?
}

/// A provider whose entries can be changed. Nothing here ever replaces an
/// existing entry: a taken name throws `FilesError.Code.alreadyExists`.
public protocol WritableFileSystem: FileSystemProvider {
    func create(_ name: String, in folder: String, isDirectory: Bool) async throws

    /// Renames in place. Changing only the case of a name is allowed.
    func rename(_ path: String, to name: String) async throws

    func move(_ paths: [String], to folder: String) async throws

    /// Copies entries next to themselves and returns the new names, in order.
    func duplicate(_ names: [String], in folder: String) async throws -> [String]

    /// Deletes for good. The Files view uses the Trash instead when it can.
    func delete(_ paths: [String]) async throws

    /// Copies files and folders from outside into the folder.
    func importItems(_ sources: [URL], to folder: String) async throws
}

/// A provider that can also zip and unzip.
public protocol ArchivingFileSystem: WritableFileSystem {
    /// Zips the entries next to them and returns the archive's name.
    func compress(_ names: [String], in folder: String) async throws -> String

    /// Extracts the archive into a new folder next to it and returns the folder's name.
    func extract(_ path: String) async throws -> String
}
