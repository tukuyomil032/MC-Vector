// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore

/// A server's folder for FilesKit, through the Rust core: it knows which
/// folders are managed and applies the same checks as the rest of the app.
struct MCVectorFileSystem: ArchivingFileSystem {
    let serverID: String

    func list(_ folder: String) async throws -> [FileEntry] {
        try await translated { () async throws(CoreError) in
            try await CoreClient.listFiles(serverID: serverID, relative: folder)
        }.map(FileEntry.init)
    }

    func folderSize(_ folder: String) async throws -> FilesKit.FolderSize {
        let size = try await translated { () async throws(CoreError) in
            try await CoreClient.folderSize(serverID: serverID, relative: folder)
        }
        return FilesKit.FolderSize(bytes: size.bytes, complete: size.complete)
    }

    func localURL(_ path: String) throws -> URL? {
        do throws(CoreError) {
            return try CoreClient.fileEntryURL(serverID: serverID, relative: path)
        } catch {
            throw FilesError(error)
        }
    }

    func create(_ name: String, in folder: String, isDirectory: Bool) async throws {
        try await translated { () async throws(CoreError) in
            try await CoreClient.createFileEntry(
                serverID: serverID, parent: folder, name: name, isDirectory: isDirectory)
        }
    }

    func rename(_ path: String, to name: String) async throws {
        try await translated { () async throws(CoreError) in
            try await CoreClient.renameFileEntry(serverID: serverID, relative: path, newName: name)
        }
    }

    func move(_ paths: [String], to folder: String) async throws {
        try await translated { () async throws(CoreError) in
            try await CoreClient.moveFileEntries(serverID: serverID, entries: paths, destination: folder)
        }
    }

    func duplicate(_ names: [String], in folder: String) async throws -> [String] {
        try await translated { () async throws(CoreError) in
            try await CoreClient.duplicateFileEntries(serverID: serverID, parent: folder, names: names)
        }
    }

    func delete(_ paths: [String]) async throws {
        try await translated { () async throws(CoreError) in
            try await CoreClient.deleteFileEntries(serverID: serverID, entries: paths)
        }
    }

    func importItems(_ sources: [URL], to folder: String) async throws {
        try await translated { () async throws(CoreError) in
            _ = try await CoreClient.importFileEntries(serverID: serverID, destination: folder, sources: sources)
        }
    }

    func compress(_ names: [String], in folder: String) async throws -> String {
        try await translated { () async throws(CoreError) in
            try await CoreClient.compressFileEntries(serverID: serverID, parent: folder, names: names)
        }
    }

    func extract(_ path: String) async throws -> String {
        try await translated { () async throws(CoreError) in
            try await CoreClient.extractFileEntry(serverID: serverID, relative: path)
        }
    }

    private func translated<Value>(_ operation: () async throws(CoreError) -> Value) async throws -> Value {
        do throws(CoreError) {
            return try await operation()
        } catch {
            throw FilesError(error)
        }
    }
}

extension FilesError {
    /// Keeps the app's own text for the error, in the app's language.
    init(_ error: CoreError) {
        let code: Code =
            switch error.code {
            case "files.already_exists": .alreadyExists
            case "files.invalid_name": .invalidName
            case "files.too_large", "import.too_large": .tooLarge
            case "import.invalid_folder": .invalidSource
            case "import.timed_out": .timedOut
            case "backup.corrupt_archive": .invalidArchive
            default: .failed
            }
        self.init(code, message: error.uiText, detail: "\(error.code): \(error.message)")
    }
}

extension FileEntry {
    init(_ item: FileItem) {
        self.init(
            name: item.name, isDirectory: item.isDirectory, size: item.size,
            modified: Date(timeIntervalSince1970: TimeInterval(item.modified)),
            created: item.created.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            childCount: item.childCount.map(Int.init))
    }
}
