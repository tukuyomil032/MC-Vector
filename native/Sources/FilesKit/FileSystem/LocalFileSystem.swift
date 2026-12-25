// SPDX-License-Identifier: MIT

import Darwin
import Dispatch
import Foundation
import Synchronization

public final class LocalFileSystem: WritableFileSystem {
    private let paths: LocalFileSystemPath
    private let queue = DispatchQueue(label: "FilesKit.LocalFileSystem", qos: .userInitiated, attributes: .concurrent)
    let limits: Limits

    public convenience init(root: URL) throws {
        try self.init(root: root, limits: Limits())
    }

    init(root: URL, limits: Limits) throws {
        paths = try LocalFileSystemPath(root: root)
        self.limits = limits
    }

    public func localURL(_ path: String) throws -> URL? {
        try paths.url(path)
    }

    func directory(_ path: String) throws -> LocalDirectory {
        try paths.directory(path)
    }

    public func list(_ folder: String) async throws -> [FileEntry] {
        try await perform { cancellation in
            let parent = try self.directory(folder)
            var result: [FileEntry] = []
            try parent.entries { entry in
                try cancellation.check()
                let name = entry.name
                let info = try Self.listedMetadata(entry)
                var childCount: Int?
                if info.isDirectory {
                    do {
                        var count = 0
                        try parent.openDirectory(name).entries { child in
                            try cancellation.check()
                            _ = try Self.listedMetadata(child)
                            count += 1
                        }
                        childCount = count
                    } catch let error as FilesError where error.code != .cancelled {
                        childCount = nil
                    }
                }
                result.append(
                    FileEntry(
                        name: name,
                        isDirectory: info.isDirectory,
                        size: info.isDirectory ? 0 : info.size,
                        modified: info.modified,
                        created: info.created,
                        childCount: childCount
                    ))
            }
            let sorted = result.sorted { left, right in
                if left.isDirectory != right.isDirectory { return left.isDirectory }
                return left.sortName < right.sortName
            }
            try cancellation.check()
            return sorted
        }
    }

    public func create(_ name: String, in folder: String, isDirectory: Bool) async throws {
        try await perform(mutation: true) { _ in
            let name = try LocalName.validate(name)
            let parent = try self.directory(folder)
            try Self.rejectLink(name, in: parent)
            if isDirectory {
                _ = try parent.mkdir(name)
            } else {
                let descriptor = try parent.createFile(name)
                close(descriptor)
            }
        }
    }

    public func rename(_ path: String, to name: String) async throws {
        try await perform(mutation: true) { cancellation in
            let newName = try LocalName.validate(name)
            let (parent, oldName) = try self.parentAndName(path)
            let source = try Self.requireMutableEntry(oldName, in: parent)
            if oldName.utf8.elementsEqual(newName.utf8) { return }
            try Self.rejectLink(newName, in: parent)
            if let destination = try parent.stat(newName),
                source.isSameEntry(as: destination),
                oldName.lowercased() == newName.lowercased()
            {
                try Self.renameCase(oldName, to: newName, in: parent, cancellation: cancellation)
            } else {
                try parent.renameExclusive(oldName, to: parent, destinationName: newName)
            }
        }
    }

    public func move(_ paths: [String], to folder: String) async throws {
        try await perform(mutation: true) { cancellation in
            if paths.isEmpty { return }
            let destinationComponents = try LocalPath.parse(folder)
            let target = try self.directory(folder)
            for path in paths {
                try cancellation.check()
                let (parent, name) = try self.parentAndName(path)
                let source = try Self.requireMutableEntry(name, in: parent)
                if try Self.isSameDirectory(parent, target) { continue }
                if source.isDirectory {
                    try self.rejectDescendant(destinationComponents, of: source)
                }
                try Self.rejectLink(name, in: target)
                try parent.renameExclusive(name, to: target, destinationName: name)
            }
        }
    }

    public func delete(_ paths: [String]) async throws {
        try await perform(mutation: true) { cancellation in
            for path in paths {
                try cancellation.check()
                let (parent, name) = try self.parentAndName(path)
                _ = try Self.requireMutableEntry(name, in: parent)
                try parent.removeTree(name, checkCancellation: cancellation.check)
            }
        }
    }

    public func folderSize(_ folder: String) async throws -> FolderSize {
        try await perform { cancellation in
            let parent = try self.directory(folder)
            let deadline = ContinuousClock.now + self.limits.folderSizeDuration
            var size = FolderSize(bytes: 0, complete: true)
            do {
                try Self.measure(parent, deadline: deadline, cancellation: cancellation, size: &size)
            } catch is FolderSizeDeadline {
                size.complete = false
            }
            try cancellation.check()
            return size
        }
    }

    func perform<T: Sendable>(
        mutation: Bool = false,
        _ work: @escaping @Sendable (LocalCancellation) throws -> T
    ) async throws -> T {
        let cancellation = LocalCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async(flags: mutation ? .barrier : []) {
                    continuation.resume(
                        with: Result {
                            try cancellation.check()
                            return try work(cancellation)
                        })
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private func parentAndName(_ path: String) throws -> (LocalDirectory, String) {
        let (parent, leaf) = try paths.resolve(path)
        guard let name = leaf else {
            throw FilesError(.invalidName, detail: "The operation requires an entry below the root.")
        }
        return (parent, name)
    }

    private static func listedMetadata(_ entry: LocalDirectoryEntry) throws -> LocalEntryMetadata {
        guard let metadata = entry.metadata else {
            let code: FilesError.Code = entry.errorCode == ENOENT ? .notFound : .failed
            throw FilesError(code, detail: "Could not inspect a directory entry.")
        }
        return metadata
    }

    private static func requireMutableEntry(_ name: String, in parent: LocalDirectory) throws -> LocalEntryMetadata {
        guard let metadata = try parent.stat(name) else {
            throw FilesError(.notFound, detail: "The entry no longer exists.")
        }
        if metadata.isLink {
            throw FilesError(.unsafePath, detail: "The entry is a symbolic link.")
        }
        guard metadata.isDirectory || metadata.isRegularFile else {
            throw FilesError(.invalidSource, detail: "The entry must be a regular file or directory.")
        }
        return metadata
    }

    private static func rejectLink(_ name: String, in parent: LocalDirectory) throws {
        if try parent.stat(name)?.isLink == true {
            throw FilesError(.unsafePath, detail: "The destination is a symbolic link.")
        }
    }

    private static func renameCase(
        _ source: String,
        to destination: String,
        in parent: LocalDirectory,
        cancellation: LocalCancellation
    ) throws {
        if source == destination { return }

        // A distinct hard link can share the source inode.
        var hasSource = false
        var hasDestination = false
        try parent.entries { entry in
            try cancellation.check()
            let name = entry.name
            hasSource = hasSource || name == source
            hasDestination = hasDestination || name == destination
        }
        if hasDestination {
            if !hasSource { return }
            throw FilesError(.alreadyExists, detail: "The destination name is already in use.")
        }

        let temporary = ".rename-\(UUID().uuidString)"
        let staging = try parent.mkdir(temporary, mode: 0o700)
        var keepStaging = false
        defer {
            if !keepStaging {
                _ = unlinkat(parent.descriptor, temporary, AT_REMOVEDIR)
            }
        }
        try cancellation.check()
        try parent.renameExclusive(source, to: staging, destinationName: "entry")
        do {
            try cancellation.check()
            try staging.renameExclusive("entry", to: parent, destinationName: destination)
        } catch {
            do {
                try staging.renameExclusive("entry", to: parent, destinationName: source)
            } catch {
                keepStaging = true
                throw FilesError(.failed, detail: "Rename rollback failed. The entry is in \(temporary).")
            }
            throw error
        }
    }

    private func rejectDescendant(_ components: [String], of source: LocalEntryMetadata) throws {
        var parent = try directory("")
        for component in components {
            guard let info = try parent.stat(component) else {
                throw FilesError(.notFound, detail: "The destination folder no longer exists.")
            }
            if info.isSameEntry(as: source) {
                throw FilesError(.invalidName, detail: "A folder cannot be moved into itself.")
            }
            parent = try parent.openDirectory(component)
        }
    }

    private static func isSameDirectory(_ first: LocalDirectory, _ second: LocalDirectory) throws -> Bool {
        var firstInfo = stat()
        var secondInfo = stat()
        guard fstat(first.descriptor, &firstInfo) == 0, fstat(second.descriptor, &secondInfo) == 0 else {
            throw FilesError(.failed, detail: "Could not identify the source and destination folders.")
        }
        return firstInfo.st_dev == secondInfo.st_dev && firstInfo.st_ino == secondInfo.st_ino
    }

    private static func measure(
        _ directory: LocalDirectory,
        deadline: ContinuousClock.Instant,
        cancellation: LocalCancellation,
        size: inout FolderSize
    ) throws {
        try cancellation.check()
        guard ContinuousClock.now < deadline else { throw FolderSizeDeadline() }
        try directory.entries { entry in
            try cancellation.check()
            guard ContinuousClock.now < deadline else { throw FolderSizeDeadline() }
            do {
                let info = try listedMetadata(entry)
                if info.isDirectory {
                    try measure(
                        directory.openDirectory(entry.name),
                        deadline: deadline,
                        cancellation: cancellation,
                        size: &size
                    )
                } else if info.isRegularFile {
                    let (sum, overflow) = size.bytes.addingReportingOverflow(info.size)
                    size.bytes = overflow ? UInt64.max : sum
                    if overflow { size.complete = false }
                } else {
                    size.complete = false
                }
            } catch let error as FilesError where error.code != .cancelled {
                size.complete = false
            }
        }
        try cancellation.check()
        guard ContinuousClock.now < deadline else { throw FolderSizeDeadline() }
    }
}

private struct FolderSizeDeadline: Error {}

final class LocalCancellation: Sendable {
    private let cancelled = Mutex(false)

    func cancel() {
        cancelled.withLock { $0 = true }
    }

    func check() throws {
        if cancelled.withLock({ $0 }) {
            throw FilesError(.cancelled, detail: "The file operation was cancelled.")
        }
    }
}
