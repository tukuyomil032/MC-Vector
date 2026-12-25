// SPDX-License-Identifier: MIT

import Darwin
import Foundation

enum LocalEntryKind: Equatable, Sendable {
    case directory
    case regularFile
    case symbolicLink
    case other
}

struct LocalEntryMetadata: Sendable {
    let kind: LocalEntryKind
    let size: UInt64
    let modified: Date
    let created: Date?
    let device: dev_t
    let inode: ino_t

    var isDirectory: Bool { kind == .directory }
    var isRegularFile: Bool { kind == .regularFile }
    var isLink: Bool { kind == .symbolicLink }

    func isSameEntry(as other: LocalEntryMetadata) -> Bool {
        device == other.device && inode == other.inode
    }

    fileprivate init(_ value: Darwin.stat) {
        switch value.st_mode & mode_t(S_IFMT) {
        case mode_t(S_IFDIR):
            kind = .directory
        case mode_t(S_IFREG):
            kind = .regularFile
        case mode_t(S_IFLNK):
            kind = .symbolicLink
        default:
            kind = .other
        }
        size = value.st_size > 0 ? UInt64(value.st_size) : 0
        modified = Date(
            timeIntervalSince1970: TimeInterval(value.st_mtimespec.tv_sec)
                + TimeInterval(value.st_mtimespec.tv_nsec) / 1_000_000_000
        )
        let birthTime = value.st_birthtimespec
        created =
            birthTime.tv_sec == 0 && birthTime.tv_nsec == 0
            ? nil
            : Date(
                timeIntervalSince1970: TimeInterval(birthTime.tv_sec)
                    + TimeInterval(birthTime.tv_nsec) / 1_000_000_000
            )
        device = value.st_dev
        inode = value.st_ino
    }
}

struct LocalDirectoryEntry: Sendable {
    let name: String
    let metadata: LocalEntryMetadata?
    let errorCode: Int32?
}

private enum LocalEntryInspection {
    case present(LocalEntryMetadata)
    case missing
    case failed(Int32)
}

final class LocalDirectory: Sendable {
    let descriptor: Int32

    fileprivate init(ownedDescriptor: Int32) {
        descriptor = ownedDescriptor
    }

    deinit {
        Darwin.close(descriptor)
    }

    func stat(_ name: String) throws -> LocalEntryMetadata? {
        switch inspect(name) {
        case .present(let metadata):
            return metadata
        case .missing:
            return nil
        case .failed(let code):
            throw pathError(code, operation: "Failed to inspect directory entry")
        }
    }

    func entries(_ body: (LocalDirectoryEntry) throws -> Void) throws {
        let copy = openat(descriptor, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard copy >= 0 else {
            throw pathError(errno, operation: "Failed to duplicate directory descriptor")
        }
        guard let stream = fdopendir(copy) else {
            let code = errno
            Darwin.close(copy)
            throw pathError(code, operation: "Failed to open directory stream")
        }
        defer { closedir(stream) }

        while true {
            errno = 0
            guard let item = readdir(stream) else {
                if errno != 0 {
                    throw pathError(errno, operation: "Failed to read directory")
                }
                return
            }
            let name = Self.name(of: item)
            if name == "." || name == ".." {
                continue
            }
            switch inspect(name) {
            case .present(let metadata):
                try body(LocalDirectoryEntry(name: name, metadata: metadata, errorCode: nil))
            case .missing:
                try body(LocalDirectoryEntry(name: name, metadata: nil, errorCode: ENOENT))
            case .failed(let code):
                try body(LocalDirectoryEntry(name: name, metadata: nil, errorCode: code))
            }
        }
    }

    func openDirectory(_ name: String) throws -> LocalDirectory {
        guard let metadata = try stat(name) else {
            throw pathError(ENOENT, operation: "Directory entry does not exist")
        }
        if metadata.isLink {
            throw FilesError(.unsafePath, detail: "Directory entry is a symbolic link")
        }
        guard metadata.isDirectory else {
            throw FilesError(.failed, detail: "Directory entry is not a directory")
        }
        return try withName(name) { pointer in
            let child = openat(descriptor, pointer, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
            guard child >= 0 else {
                throw pathError(errno, operation: "Failed to open directory")
            }
            var opened = Darwin.stat()
            guard fstat(child, &opened) == 0 else {
                let code = errno
                Darwin.close(child)
                throw pathError(code, operation: "Failed to inspect opened directory")
            }
            guard LocalEntryMetadata(opened).isSameEntry(as: metadata) else {
                Darwin.close(child)
                throw FilesError(.unsafePath, detail: "Directory changed while it was opened")
            }
            return LocalDirectory(ownedDescriptor: child)
        }
    }

    @discardableResult
    func mkdir(_ name: String, mode: mode_t = 0o777) throws -> LocalDirectory {
        try withName(name) { pointer in
            guard mkdirat(descriptor, pointer, mode) == 0 else {
                throw pathError(errno, operation: "Failed to create directory")
            }
        }
        let created = try stat(name)
        do {
            return try openDirectory(name)
        } catch {
            if let created {
                let current = try? stat(name)
                if let current, current.isSameEntry(as: created) {
                    _ = try? withName(name) { pointer in
                        unlinkat(descriptor, pointer, AT_REMOVEDIR)
                    }
                }
            }
            throw error
        }
    }

    func createFile(_ name: String, mode: mode_t = 0o666) throws -> Int32 {
        try withName(name) { pointer in
            let file = openat(
                descriptor,
                pointer,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW_ANY,
                mode
            )
            guard file >= 0 else {
                throw pathError(errno, operation: "Failed to create file")
            }
            return file
        }
    }

    func openFileReadOnly(_ name: String) throws -> Int32 {
        guard let metadata = try stat(name) else {
            throw pathError(ENOENT, operation: "File does not exist")
        }
        if metadata.isLink {
            throw FilesError(.unsafePath, detail: "File entry is a symbolic link")
        }
        guard metadata.isRegularFile else {
            throw FilesError(.invalidSource, detail: "File entry is not a regular file")
        }
        return try withName(name) { pointer in
            let file = openat(descriptor, pointer, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY)
            guard file >= 0 else {
                throw pathError(errno, operation: "Failed to open file")
            }
            var opened = Darwin.stat()
            guard fstat(file, &opened) == 0 else {
                let code = errno
                Darwin.close(file)
                throw pathError(code, operation: "Failed to inspect opened file")
            }
            let openedMetadata = LocalEntryMetadata(opened)
            guard openedMetadata.isRegularFile, openedMetadata.isSameEntry(as: metadata) else {
                Darwin.close(file)
                throw FilesError(.invalidSource, detail: "File changed while it was opened")
            }
            return file
        }
    }

    func renameExclusive(
        _ sourceName: String,
        to destination: LocalDirectory,
        destinationName: String
    ) throws {
        try withName(sourceName) { sourcePointer in
            try withName(destinationName) { destinationPointer in
                guard
                    renameatx_np(
                        descriptor,
                        sourcePointer,
                        destination.descriptor,
                        destinationPointer,
                        UInt32(RENAME_EXCL | RENAME_NOFOLLOW_ANY)
                    ) == 0
                else {
                    let code = errno
                    if code == EEXIST {
                        throw FilesError(.alreadyExists, detail: "Destination already exists")
                    }
                    throw pathError(code, operation: "Failed to move directory entry")
                }
            }
        }
    }

    func removeTree(
        _ name: String,
        allowTopLevelLink: Bool = false,
        checkCancellation: () throws -> Void = {}
    ) throws {
        guard let metadata = try stat(name) else {
            throw pathError(ENOENT, operation: "Directory entry does not exist")
        }
        if metadata.isLink && !allowTopLevelLink {
            throw FilesError(.unsafePath, detail: "Refusing to remove a symbolic link")
        }
        try removeEntry(name, metadata: metadata, checkCancellation: checkCancellation)
    }

    private func removeEntry(
        _ name: String,
        metadata: LocalEntryMetadata,
        checkCancellation: () throws -> Void
    ) throws {
        try checkCancellation()
        if metadata.isDirectory {
            let child = try openDirectory(name)
            try child.entries { entry in
                try checkCancellation()
                guard let childMetadata = entry.metadata else {
                    throw pathError(entry.errorCode ?? EIO, operation: "Failed to inspect directory entry")
                }
                try child.removeEntry(entry.name, metadata: childMetadata, checkCancellation: checkCancellation)
            }
            try withName(name) { pointer in
                guard unlinkat(descriptor, pointer, AT_REMOVEDIR) == 0 else {
                    throw pathError(errno, operation: "Failed to remove directory")
                }
            }
        } else {
            try withName(name) { pointer in
                guard unlinkat(descriptor, pointer, 0) == 0 else {
                    throw pathError(errno, operation: "Failed to remove directory entry")
                }
            }
        }
    }

    private func inspect(_ name: String) -> LocalEntryInspection {
        do {
            return try withName(name) { pointer in
                var value = Darwin.stat()
                if fstatat(descriptor, pointer, &value, AT_SYMLINK_NOFOLLOW) == 0 {
                    return .present(LocalEntryMetadata(value))
                }
                let code = errno
                return code == ENOENT ? .missing : .failed(code)
            }
        } catch {
            return .failed(EINVAL)
        }
    }

    private static func name(of item: UnsafeMutablePointer<dirent>) -> String {
        withUnsafePointer(to: &item.pointee.d_name) { namePointer in
            namePointer.withMemoryRebound(
                to: CChar.self,
                capacity: MemoryLayout.size(ofValue: item.pointee.d_name)
            ) {
                String(cString: $0)
            }
        }
    }
}

final class LocalFileSystemPath: Sendable {
    let rootURL: URL
    private let root: LocalDirectory

    init(root url: URL) throws {
        guard url.isFileURL else {
            throw FilesError(.unsafePath, detail: "Root must be a file URL")
        }
        guard !url.path.utf8.contains(0) else {
            throw FilesError(.unsafePath, detail: "Root path contains a null character")
        }
        guard let resolvedPath = realPath(url.path) else {
            throw pathError(errno, operation: "Failed to resolve root directory")
        }
        rootURL = URL(fileURLWithPath: resolvedPath, isDirectory: true)
        root = try Self.openAbsoluteDirectory(rootURL)
    }

    func directory(_ path: String) throws -> LocalDirectory {
        let components = try LocalPath.parse(path)
        var current = try openRoot()
        for component in components {
            current = try current.openDirectory(component)
        }
        return current
    }

    func resolve(_ path: String) throws -> (parent: LocalDirectory, name: String?) {
        let components = try LocalPath.parse(path)
        guard let name = components.last else {
            return (try openRoot(), nil)
        }
        var parent = try openRoot()
        for component in components.dropLast() {
            parent = try parent.openDirectory(component)
        }
        if let metadata = try parent.stat(name), metadata.isLink {
            throw FilesError(.unsafePath, detail: "Path contains a symbolic link")
        }
        return (parent, name)
    }

    func url(_ path: String) throws -> URL? {
        let components = try LocalPath.parse(path)
        let resolved = try resolve(path)
        guard resolved.name != nil else {
            return rootURL
        }
        return components.reduce(rootURL) { $0.appendingPathComponent($1, isDirectory: false) }
    }

    static func externalEntry(_ url: URL) throws -> (
        parent: LocalDirectory,
        name: String,
        metadata: LocalEntryMetadata
    ) {
        guard url.isFileURL else {
            throw FilesError(.invalidSource, detail: "Selected source must be a file URL")
        }
        try requireNormalizedAbsolutePath(url.path)
        let standardized = url.standardizedFileURL
        guard standardized.path != "/" else {
            throw FilesError(.invalidSource, detail: "Selected source must have a file name")
        }
        let name = standardized.lastPathComponent
        let parent = try openAbsoluteDirectory(standardized.deletingLastPathComponent())
        guard let metadata = try parent.stat(name) else {
            throw FilesError(.notFound, detail: "Selected source no longer exists")
        }
        if metadata.isLink {
            throw FilesError(.unsafePath, detail: "Selected source is a symbolic link")
        }
        guard metadata.isDirectory || metadata.isRegularFile else {
            throw FilesError(.invalidSource, detail: "Selected source is not a file or directory")
        }
        return (parent, name, metadata)
    }

    private func openRoot() throws -> LocalDirectory {
        let descriptor = open(rootURL.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard descriptor >= 0 else {
            throw pathError(errno, operation: "Failed to open the resolved root directory")
        }
        let current = LocalDirectory(ownedDescriptor: descriptor)
        var originalInfo = Darwin.stat()
        var currentInfo = Darwin.stat()
        guard fstat(root.descriptor, &originalInfo) == 0, fstat(current.descriptor, &currentInfo) == 0 else {
            throw pathError(errno, operation: "Failed to identify the resolved root directory")
        }
        guard originalInfo.st_dev == currentInfo.st_dev, originalInfo.st_ino == currentInfo.st_ino else {
            throw FilesError(.unsafePath, detail: "The resolved root directory was replaced")
        }
        return current
    }

    private static func openAbsoluteDirectory(_ url: URL) throws -> LocalDirectory {
        guard url.isFileURL else {
            throw FilesError(.unsafePath, detail: "Directory must be a file URL")
        }
        let path = url.path
        try requireNormalizedAbsolutePath(path)
        let rootDescriptor = open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard rootDescriptor >= 0 else {
            throw pathError(errno, operation: "Failed to open filesystem root")
        }
        var current = LocalDirectory(ownedDescriptor: rootDescriptor)
        let components = pathComponents(path)
        for component in components {
            current = try current.openDirectory(component)
        }
        return current
    }
}

enum LocalPath {
    static func parse(_ path: String) throws -> [String] {
        if path.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            throw FilesError(.unsafePath, detail: "Relative path contains control characters")
        }
        if path.utf8.first == 0x2F || path.utf8.first == 0x5C || isDrivePath(path) {
            throw FilesError(.unsafePath, detail: "Absolute paths are not allowed")
        }
        if path.utf8.contains(0x5C) {
            throw FilesError(.unsafePath, detail: "Relative path contains a backslash")
        }
        guard !path.isEmpty else {
            return []
        }

        var rawComponents = path.utf8.split(separator: 0x2F, omittingEmptySubsequences: false)
        if rawComponents.last?.isEmpty == true {
            rawComponents.removeLast()
        }
        guard rawComponents.allSatisfy({ !$0.isEmpty }) else {
            throw FilesError(.unsafePath, detail: "Relative path contains an empty component")
        }
        let components = rawComponents.map { String(decoding: $0, as: UTF8.self) }
        guard components.allSatisfy({ $0 != "." && $0 != ".." }) else {
            throw FilesError(.unsafePath, detail: "Path traversal is not allowed")
        }
        return components
    }

    private static func isDrivePath(_ path: String) -> Bool {
        let bytes = Array(path.utf8.prefix(2))
        guard bytes.count == 2, bytes[1] == 0x3A else {
            return false
        }
        return (0x41...0x5A).contains(bytes[0]) || (0x61...0x7A).contains(bytes[0])
    }
}

enum LocalName {
    static func validate(_ name: String) throws -> String {
        let scalars = name.unicodeScalars
        guard let first = scalars.firstIndex(where: { !$0.properties.isWhitespace }),
            let last = scalars.lastIndex(where: { !$0.properties.isWhitespace })
        else {
            throw invalidName
        }
        let trimmed = String(scalars[first...last])
        guard trimmed != ".", trimmed != "..", trimmed.utf8.count <= 255,
            !trimmed.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }),
            !trimmed.utf8.contains(where: { $0 == 0x2F || $0 == 0x5C || $0 == 0x3A })
        else {
            throw invalidName
        }
        return trimmed
    }

    static func numbered(
        base: String, suffix: String, number: Int, preserveWhitespace: Bool = false
    ) throws -> String {
        let ordinal = number == 1 ? "" : " \(number)"
        let candidate = "\(base)\(ordinal)\(suffix)"
        let validated = try validate(candidate)
        if preserveWhitespace {
            guard candidate.utf8.count <= 255,
                !candidate.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
            else {
                throw invalidName
            }
            return candidate
        }
        return validated
    }

    private static var invalidName: FilesError {
        FilesError(.invalidName, detail: "The name is empty or uses unsupported characters")
    }
}

private func withName<T>(_ name: String, _ body: (UnsafePointer<CChar>) throws -> T) throws -> T {
    guard
        !name.isEmpty,
        name != ".",
        name != "..",
        !name.utf8.contains(0x2F),
        !name.utf8.contains(0)
    else {
        throw FilesError(.unsafePath, detail: "Directory entry name is not a single component")
    }
    return try name.withCString(body)
}

private func realPath(_ path: String) -> String? {
    guard let resolved = realpath(path, nil) else {
        return nil
    }
    defer { free(resolved) }
    return String(cString: resolved)
}

private func pathError(_ code: Int32, operation: String) -> FilesError {
    let kind: FilesError.Code
    switch code {
    case ENOENT:
        kind = .notFound
    case ELOOP:
        kind = .unsafePath
    case EEXIST:
        kind = .alreadyExists
    default:
        kind = .failed
    }
    return FilesError(kind, detail: "\(operation) (POSIX error \(code))")
}

private func pathComponents(_ absolutePath: String) -> [String] {
    let bytes = Array(absolutePath.utf8.dropFirst())
    return bytes.split(separator: 0x2F, omittingEmptySubsequences: true)
        .map { String(decoding: $0, as: UTF8.self) }
}

private func requireNormalizedAbsolutePath(_ path: String) throws {
    guard path.utf8.first == 0x2F else {
        throw FilesError(.unsafePath, detail: "Directory path must be absolute")
    }
    guard !path.utf8.contains(0) else {
        throw FilesError(.unsafePath, detail: "Directory path contains a null character")
    }
    let components = Array(path.utf8.dropFirst()).split(separator: 0x2F, omittingEmptySubsequences: true)
    guard !components.contains(where: { $0.elementsEqual([0x2E]) || $0.elementsEqual([0x2E, 0x2E]) }) else {
        throw FilesError(.unsafePath, detail: "Directory path is not normalized")
    }
}
