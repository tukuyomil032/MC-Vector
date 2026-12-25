// SPDX-License-Identifier: MIT

import Darwin
import Foundation

struct LocalFileSystemArchiveLimits: Sendable {
    var maxEntries = 100_000
    var maxArchiveBytes: UInt64 = 2 * 1_024 * 1_024 * 1_024
    var maxEntryCompressedBytes: UInt64 = 2 * 1_024 * 1_024 * 1_024
    var maxEntryBytes: UInt64 = 2 * 1_024 * 1_024 * 1_024
    var maxTotalBytes: UInt64 = 8 * 1_024 * 1_024 * 1_024
    var maxPathBytes = 255
    var maxComponentBytes = 255
    var maxDepth = 32
    var maxCompressionRatio: UInt64 = 100
    var duration: Duration = .seconds(300)
    var maxNameAttempts = 10_000
}

extension LocalFileSystem: ArchivingFileSystem {
    public func compress(_ names: [String], in folder: String) async throws -> String {
        try await compress(names, in: folder, archiveLimits: .init())
    }

    public func extract(_ path: String) async throws -> String {
        try await extract(path, archiveLimits: .init())
    }

    func compress(
        _ names: [String], in folder: String, archiveLimits: LocalFileSystemArchiveLimits
    ) async throws -> String {
        try await perform(mutation: true) { cancellation in
            guard !names.isEmpty else {
                throw FilesError(.invalidName, detail: "Select at least one entry.")
            }
            guard names.count <= archiveLimits.maxEntries else {
                throw FilesError(.tooLarge, detail: "Too many entries were selected.")
            }
            for name in names {
                _ = try LocalName.validate(name)
            }
            let base = names.count == 1 ? names[0] : "Archive"
            let parent = try self.directory(folder)
            let parentURL = try self.archiveDirectoryURL(folder)
            let operation = ArchiveOperation(limits: archiveLimits, cancellation: cancellation)
            try operation.check()
            let staging = try makeStaging(in: parent, prefix: ".archive-")
            defer { removeOwnedStaging(staging, from: parent) }
            let stagingURL = parentURL.appendingPathComponent(staging.name, isDirectory: true)
            let contents = try makeStaging(in: parent, prefix: ".archive-")
            defer { removeOwnedStaging(contents, from: parent) }
            let contentsURL = parentURL.appendingPathComponent(contents.name, isDirectory: true)
            try operation.stage(
                names, from: parent, to: contents.directory,
                entryBytes: archiveLimits.maxEntryBytes, totalBytes: archiveLimits.maxTotalBytes
            )
            let expected = try operation.inspect(contents.directory)
            let outputName = ".output.zip"
            close(try staging.directory.createFile(outputName, mode: 0o600))
            let outputURL = stagingURL.appendingPathComponent(outputName)
            try LocalFileSystemArchiveProcess.run(
                [
                    "-c", "-k", "--norsrc", "--noextattr", "--noqtn",
                    contentsURL.path,
                    outputURL.path,
                ],
                failure: .failed,
                check: operation.check
            ) {
                if let size = try staging.directory.stat(outputName)?.size, size > archiveLimits.maxArchiveBytes {
                    throw FilesError(.tooLarge, detail: "The compressed archive exceeds the size limit.")
                }
            }
            let archived = try LocalFileSystemArchiveZip.read(outputURL, limits: archiveLimits, check: operation.check)
            guard archived == expected else {
                throw FilesError(.invalidArchive, detail: "The archive does not match the selected entries.")
            }
            return try operation.install(outputName, from: staging.directory, in: parent, base: base, suffix: ".zip")
        }
    }

    func extract(_ path: String, archiveLimits: LocalFileSystemArchiveLimits) async throws -> String {
        try await perform(mutation: true) { cancellation in
            let components = try LocalPath.parse(path)
            guard let name = components.last, name.utf8.count > 4, name.suffix(4).lowercased() == ".zip" else {
                throw FilesError(.invalidName, detail: "Select a .zip archive with a nonempty name.")
            }
            let stem = String(name.dropLast(4))
            _ = try LocalName.validate(stem)
            let folder = components.dropLast().joined(separator: "/")
            let parent = try self.directory(folder)
            let parentURL = try self.archiveDirectoryURL(folder)
            let operation = ArchiveOperation(limits: archiveLimits, cancellation: cancellation)
            try operation.check()
            let staging = try makeStaging(in: parent, prefix: ".archive-")
            defer { removeOwnedStaging(staging, from: parent) }
            let stagingURL = parentURL.appendingPathComponent(staging.name, isDirectory: true)

            // Read and extract the same private snapshot, even if the original changes.
            guard let source = try parent.stat(name) else {
                throw FilesError(.notFound, detail: "The archive no longer exists.")
            }
            guard !source.isLink else {
                throw FilesError(.unsafePath, detail: "The archive is a symbolic link.")
            }
            guard source.isRegularFile else {
                throw FilesError(.invalidArchive, detail: "The archive must be a regular file.")
            }
            try operation.stage(
                [name], from: parent, to: staging.directory, as: "input.zip",
                entryBytes: archiveLimits.maxArchiveBytes, totalBytes: archiveLimits.maxArchiveBytes
            )
            let inputURL = stagingURL.appendingPathComponent("input.zip")
            let expected = try LocalFileSystemArchiveZip.read(inputURL, limits: archiveLimits, check: operation.check)
            let contents = try makeStaging(in: parent, prefix: ".archive-")
            var installed = false
            defer {
                if !installed {
                    Self.makeArchiveDirectoriesRemovable(contents.directory)
                    removeOwnedStaging(contents, from: parent)
                }
            }
            let contentsURL = parentURL.appendingPathComponent(contents.name, isDirectory: true)
            try LocalFileSystemArchiveProcess.run(
                ["-x", "-k", "--norsrc", "--noextattr", "--noqtn", inputURL.path, contentsURL.path],
                failure: .invalidArchive,
                check: operation.check
            ) {
                _ = try operation.inspect(contents.directory, collecting: false, expected: expected)
            }
            guard try operation.inspect(contents.directory) == expected else {
                throw FilesError(.invalidArchive, detail: "The extracted entries do not match the archive directory.")
            }
            guard let staged = try parent.stat(contents.name),
                staged.isDirectory, staged.device == contents.device, staged.inode == contents.inode
            else {
                throw FilesError(.unsafePath, detail: "The extraction staging directory was replaced.")
            }
            let finalName = try operation.install(contents.name, from: parent, in: parent, base: stem)
            installed = true
            return finalName
        }
    }

    private func archiveDirectoryURL(_ folder: String) throws -> URL {
        guard let url = try localURL(folder), url.path.hasPrefix("/") else {
            throw FilesError(.unsafePath, detail: "Could not resolve the archive folder to an absolute path.")
        }
        return url
    }

    private static func makeArchiveDirectoriesRemovable(_ directory: LocalDirectory) {
        _ = fchmod(directory.descriptor, 0o700)
        try? directory.entries { entry in
            guard entry.metadata?.isDirectory == true else { return }
            _ = entry.name.withCString {
                fchmodat(directory.descriptor, $0, 0o700, AT_SYMLINK_NOFOLLOW)
            }
            if let child = try? directory.openDirectory(entry.name) {
                makeArchiveDirectoriesRemovable(child)
            }
        }
    }
}

private struct ArchiveOperation {
    let limits: LocalFileSystemArchiveLimits
    let cancellation: LocalCancellation
    private let deadline: ContinuousClock.Instant

    init(limits: LocalFileSystemArchiveLimits, cancellation: LocalCancellation) {
        self.limits = limits
        self.cancellation = cancellation
        deadline = ContinuousClock.now + limits.duration
    }

    func check() throws {
        try cancellation.check()
        guard ContinuousClock.now < deadline else {
            throw FilesError(.timedOut, detail: "The archive operation took too long.")
        }
    }

    func stage(
        _ names: [String], from parent: LocalDirectory, to target: LocalDirectory, as stagedName: String? = nil,
        entryBytes: UInt64, totalBytes: UInt64
    ) throws {
        let maxEntries = max(limits.maxEntries, names.count)
        var budget = LocalCopyBudget(
            limits: .init(
                maxImportFiles: UInt64(maxEntries),
                maxImportTotalBytes: totalBytes,
                maxImportSingleFileBytes: entryBytes,
                maxImportDepth: max(1, limits.maxDepth) - 1,
                importDuration: ContinuousClock.now.duration(to: deadline)
            ),
            maxEntries: maxEntries
        )
        for name in names {
            try check()
            guard let metadata = try parent.stat(name) else {
                throw FilesError(.notFound, detail: "A selected entry no longer exists.")
            }
            if stagedName != nil, !metadata.isRegularFile {
                throw FilesError(
                    metadata.isLink ? .unsafePath : .invalidArchive,
                    detail: "The archive must be a regular file."
                )
            }
            let snapshot = try preflightCopy(
                name, metadata: metadata, in: parent, depth: 0, budget: &budget, cancellation: cancellation
            )
            try copy(
                snapshot, from: parent, to: target, as: stagedName ?? name, cancellation: cancellation,
                deadlineBudget: budget
            )
        }
    }

    func inspect(
        _ root: LocalDirectory, collecting: Bool = true, expected: [String: LocalFileSystemArchiveZip.Entry]? = nil
    ) throws -> [String: LocalFileSystemArchiveZip.Entry] {
        var paths: [String: LocalFileSystemArchiveZip.Entry] = [:]
        var entries = 0
        var bytes: UInt64 = 0

        func walk(_ directory: LocalDirectory, prefix: String, depth: Int) throws {
            try directory.entries { entry in
                try check()
                if entry.metadata == nil, entry.errorCode == ENOENT, !collecting { return }
                guard let metadata = entry.metadata, metadata.isDirectory || metadata.isRegularFile else {
                    throw FilesError(.invalidArchive, detail: "An archived entry is not a regular file or folder.")
                }
                guard entries < limits.maxEntries, depth <= limits.maxDepth else {
                    throw FilesError(.tooLarge, detail: "The archive exceeds the entry count or nesting limit.")
                }
                entries += 1
                let path = (prefix + entry.name).precomposedStringWithCanonicalMapping
                if collecting {
                    let kind: LocalFileSystemArchiveZip.Entry = metadata.isDirectory ? .directory : .file(metadata.size)
                    guard paths.updateValue(kind, forKey: path) == nil else {
                        throw FilesError(.invalidArchive, detail: "Archived entries resolve to the same path.")
                    }
                }
                if metadata.isDirectory {
                    try walk(directory.openDirectory(entry.name), prefix: path + "/", depth: depth + 1)
                } else {
                    let sum = bytes.addingReportingOverflow(metadata.size)
                    guard metadata.size <= limits.maxEntryBytes, !sum.overflow,
                        sum.partialValue <= limits.maxTotalBytes
                    else {
                        throw FilesError(.tooLarge, detail: "The archive exceeds the extracted size limit.")
                    }
                    bytes = sum.partialValue
                    if case .file(let declaredSize) = expected?[path], metadata.size > declaredSize {
                        throw FilesError(.invalidArchive, detail: "An extracted file grew beyond its declared size.")
                    }
                }
            }
        }

        try check()
        try walk(root, prefix: "", depth: 1)
        return paths
    }

    func install(
        _ name: String, from staging: LocalDirectory, in parent: LocalDirectory, base: String, suffix: String = ""
    ) throws -> String {
        guard limits.maxNameAttempts > 0 else {
            throw FilesError(.alreadyExists, detail: "No available archive name.")
        }
        for number in 1...limits.maxNameAttempts {
            try check()
            let candidate = try LocalName.numbered(
                base: base, suffix: suffix, number: number, preserveWhitespace: true
            )
            if try parent.stat(candidate) != nil { continue }
            do {
                try staging.renameExclusive(name, to: parent, destinationName: candidate)
                return candidate
            } catch let error as FilesError where error.code == .alreadyExists {
                continue
            } catch let error as FilesError where error.code == .unsafePath {
                if try parent.stat(candidate)?.isLink == true { continue }
                throw error
            }
        }
        throw FilesError(.alreadyExists, detail: "No available archive name.")
    }
}
