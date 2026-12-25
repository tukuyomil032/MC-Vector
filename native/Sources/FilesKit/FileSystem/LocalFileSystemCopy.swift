// SPDX-License-Identifier: MIT

import Darwin
import Foundation

extension LocalFileSystem {
    struct Limits: Sendable {
        var maxImportTopLevelEntries: Int
        var maxImportFiles: UInt64
        var maxImportTotalBytes: UInt64
        var maxImportSingleFileBytes: UInt64
        var maxImportDepth: Int
        var importDuration: Duration
        var maxDuplicateNameAttempts: Int
        var folderSizeDuration: Duration

        init(
            maxImportTopLevelEntries: Int = 1_024,
            maxImportFiles: UInt64 = 100_000,
            maxImportTotalBytes: UInt64 = 8 * 1_024 * 1_024 * 1_024,
            maxImportSingleFileBytes: UInt64 = 2 * 1_024 * 1_024 * 1_024,
            maxImportDepth: Int = 32,
            importDuration: Duration = .seconds(300),
            maxDuplicateNameAttempts: Int = 10_000,
            folderSizeDuration: Duration = .seconds(3)
        ) {
            self.maxImportTopLevelEntries = maxImportTopLevelEntries
            self.maxImportFiles = maxImportFiles
            self.maxImportTotalBytes = maxImportTotalBytes
            self.maxImportSingleFileBytes = maxImportSingleFileBytes
            self.maxImportDepth = maxImportDepth
            self.importDuration = importDuration
            self.maxDuplicateNameAttempts = maxDuplicateNameAttempts
            self.folderSizeDuration = folderSizeDuration
        }
    }

    public func duplicate(_ names: [String], in folder: String) async throws -> [String] {
        try await perform(mutation: true) { [self] cancellation in
            let parent = try self.directory(folder)
            var results: [String] = []
            results.reserveCapacity(names.count)
            for name in names {
                try cancellation.check()
                results.append(
                    try duplicateEntry(
                        name, in: parent, limits: self.limits,
                        cancellation: cancellation))
            }
            return results
        }
    }

    public func importItems(_ sources: [URL], to folder: String) async throws {
        try await perform(mutation: true) { [self] cancellation in
            let destination = try self.directory(folder)
            try importEntries(sources, to: destination, limits: self.limits, cancellation: cancellation)
        }
    }

}

struct LocalCopyBudget {
    let limits: LocalFileSystem.Limits
    private let deadline: ContinuousClock.Instant
    private let clock = ContinuousClock()
    private let maxEntries: Int?
    private var entryCount = 0
    private(set) var fileCount: UInt64 = 0
    private(set) var byteCount: UInt64 = 0

    init(limits: LocalFileSystem.Limits, maxEntries: Int? = nil) {
        self.limits = limits
        self.maxEntries = maxEntries
        deadline = ContinuousClock.now + limits.importDuration
    }

    mutating func reserveEntry() throws {
        guard let maxEntries else { return }
        guard entryCount < maxEntries else {
            throw FilesError(.tooLarge, detail: "The copy exceeds the entry count limit")
        }
        entryCount += 1
    }

    mutating func reserveFile(_ size: UInt64, depth: Int, cancellation: LocalCancellation) throws {
        try check(cancellation)
        guard depth <= limits.maxImportDepth else {
            throw FilesError(.tooLarge, detail: "The selected folder is nested too deeply")
        }
        guard size <= limits.maxImportSingleFileBytes else {
            throw FilesError(.tooLarge, detail: "A selected file exceeds the copy size limit")
        }
        let nextFileCount = fileCount.addingReportingOverflow(1)
        let nextByteCount = byteCount.addingReportingOverflow(size)
        guard !nextFileCount.overflow, nextFileCount.partialValue <= limits.maxImportFiles else {
            throw FilesError(.tooLarge, detail: "The copy exceeds the file count limit")
        }
        guard !nextByteCount.overflow, nextByteCount.partialValue <= limits.maxImportTotalBytes else {
            throw FilesError(.tooLarge, detail: "The copy exceeds the total size limit")
        }
        fileCount = nextFileCount.partialValue
        byteCount = nextByteCount.partialValue
    }

    func check(_ cancellation: LocalCancellation) throws {
        try cancellation.check()
        guard clock.now < deadline else {
            throw FilesError(.timedOut, detail: "The copy took too long")
        }
    }
}

struct CopySnapshot {
    let name: String
    let metadata: LocalEntryMetadata
    let children: [CopySnapshot]
}

struct StagingDirectory {
    let name: String
    let directory: LocalDirectory
    let device: dev_t
    let inode: ino_t
}

private struct CommittedCopy {
    let name: String
    let device: dev_t
    let inode: ino_t
}

private func duplicateEntry(
    _ rawName: String,
    in parent: LocalDirectory,
    limits: LocalFileSystem.Limits,
    cancellation: LocalCancellation
) throws -> String {
    let name = try LocalName.validate(rawName)
    guard let sourceMetadata = try parent.stat(name) else {
        throw FilesError(.notFound, detail: "The item to duplicate was not found")
    }
    var budget = LocalCopyBudget(limits: limits)
    let snapshot = try preflightCopy(
        name, metadata: sourceMetadata, in: parent, depth: 0, budget: &budget,
        cancellation: cancellation)
    let staging = try makeStaging(in: parent, prefix: ".duplicate-")
    defer { removeOwnedStaging(staging, from: parent) }
    try copy(
        snapshot, from: parent, to: staging.directory, as: "entry", cancellation: cancellation,
        deadlineBudget: budget)

    let (stem, fileExtension) = copyStemAndExtension(name, isDirectory: sourceMetadata.kind == .directory)
    guard limits.maxDuplicateNameAttempts > 0 else {
        throw FilesError(.alreadyExists, detail: "The duplicate name limit was reached")
    }
    for number in 1...limits.maxDuplicateNameAttempts {
        try budget.check(cancellation)
        let candidate = try LocalName.numbered(
            base: "\(stem) copy",
            suffix: fileExtension,
            number: number
        )
        if try parent.stat(candidate) != nil { continue }
        do {
            guard let staged = try staging.directory.stat("entry") else {
                throw FilesError(.failed, detail: "The staged duplicate disappeared")
            }
            try staging.directory.renameExclusive("entry", to: parent, destinationName: candidate)
            do {
                try budget.check(cancellation)
            } catch {
                guard let current = try parent.stat(candidate), current.device == staged.device,
                    current.inode == staged.inode
                else {
                    throw FilesError(.failed, detail: "The duplicate was created but could not be removed")
                }
                try parent.removeTree(candidate)
                throw error
            }
            return candidate
        } catch let error as FilesError where error.code == .alreadyExists {
            continue
        } catch let error as FilesError where error.code == .unsafePath {
            if try parent.stat(candidate)?.isLink == true { continue }
            throw error
        }
    }
    throw FilesError(.alreadyExists, detail: "The duplicate name limit was reached")
}

func importEntries(
    _ sources: [URL],
    to destination: LocalDirectory,
    limits: LocalFileSystem.Limits,
    cancellation: LocalCancellation
) throws {
    guard sources.count <= limits.maxImportTopLevelEntries else {
        throw FilesError(.tooLarge, detail: "Too many items were selected")
    }
    guard !sources.isEmpty else { return }

    var budget = LocalCopyBudget(limits: limits)
    var snapshots: [(url: URL, snapshot: CopySnapshot)] = []
    snapshots.reserveCapacity(sources.count)
    for source in sources {
        try budget.check(cancellation)
        let (sourceParent, name, metadata) = try LocalFileSystemPath.externalEntry(source)
        try validateRawCopyName(name)
        try rejectDestinationInsideSource(
            metadata, sourceName: name, sourceParent: sourceParent,
            destination: destination)
        let snapshot = try preflightCopy(
            name, metadata: metadata, in: sourceParent, depth: 0,
            budget: &budget, cancellation: cancellation)
        snapshots.append((source, snapshot))
    }

    let staging = try makeStaging(in: destination, prefix: ".import-")
    var preserveStaging = false
    defer {
        if !preserveStaging {
            removeOwnedStaging(staging, from: destination)
        }
    }

    for (url, snapshot) in snapshots {
        try budget.check(cancellation)
        let (sourceParent, name, metadata) = try LocalFileSystemPath.externalEntry(url)
        guard Data(name.utf8) == Data(snapshot.name.utf8), sameEntry(metadata, snapshot.metadata) else {
            throw FilesError(.invalidSource, detail: "A selected item changed during the copy")
        }
        try copy(
            snapshot, from: sourceParent, to: staging.directory, as: snapshot.name,
            cancellation: cancellation, deadlineBudget: budget)
    }

    try commitImport(
        snapshots.map(\.snapshot.name), from: staging.directory, to: destination,
        cancellation: cancellation, budget: budget
    ) { shouldPreserve in
        preserveStaging = shouldPreserve
    }
}

func preflightCopy(
    _ name: String,
    metadata: LocalEntryMetadata,
    in parent: LocalDirectory,
    depth: Int,
    budget: inout LocalCopyBudget,
    cancellation: LocalCancellation
) throws -> CopySnapshot {
    try budget.check(cancellation)
    try budget.reserveEntry()
    switch metadata.kind {
    case .symbolicLink:
        throw FilesError(.unsafePath, detail: "Symbolic links cannot be copied")
    case .other:
        throw FilesError(.invalidSource, detail: "Only regular files and folders can be copied")
    case .regularFile:
        try budget.reserveFile(metadata.size, depth: depth, cancellation: cancellation)
        return CopySnapshot(name: name, metadata: metadata, children: [])
    case .directory:
        guard depth <= budget.limits.maxImportDepth else {
            throw FilesError(.tooLarge, detail: "The selected folder is nested too deeply")
        }
        let directory = try parent.openDirectory(name)
        var children: [CopySnapshot] = []
        try directory.entries { entry in
            try budget.check(cancellation)
            guard let childMetadata = entry.metadata else {
                throw FilesError(.failed, detail: "A selected folder entry could not be inspected")
            }
            try validateRawCopyName(entry.name)
            children.append(
                try preflightCopy(
                    entry.name, metadata: childMetadata, in: directory,
                    depth: depth + 1, budget: &budget,
                    cancellation: cancellation))
        }
        return CopySnapshot(name: name, metadata: metadata, children: children)
    }
}

func copy(
    _ snapshot: CopySnapshot,
    from sourceParent: LocalDirectory,
    to destinationParent: LocalDirectory,
    as destinationName: String,
    cancellation: LocalCancellation,
    deadlineBudget: LocalCopyBudget
) throws {
    try deadlineBudget.check(cancellation)
    guard let current = try sourceParent.stat(snapshot.name) else {
        throw FilesError(.notFound, detail: "A selected item disappeared during the copy")
    }
    if current.isLink {
        throw FilesError(.unsafePath, detail: "A selected item became a symbolic link")
    }
    guard sameEntry(current, snapshot.metadata) else {
        throw FilesError(.invalidSource, detail: "A selected item changed during the copy")
    }

    switch snapshot.metadata.kind {
    case .symbolicLink:
        throw FilesError(.unsafePath, detail: "Symbolic links cannot be copied")
    case .other:
        throw FilesError(.invalidSource, detail: "Only regular files and folders can be copied")
    case .regularFile:
        try copyFile(
            snapshot, from: sourceParent, to: destinationParent, as: destinationName,
            cancellation: cancellation, budget: deadlineBudget)
    case .directory:
        let source = try sourceParent.openDirectory(snapshot.name)
        guard try sourceParent.stat(snapshot.name).map({ sameEntry($0, snapshot.metadata) }) == true else {
            throw FilesError(.invalidSource, detail: "A selected folder changed during the copy")
        }
        let target = try destinationParent.mkdir(destinationName)
        var remaining: [Data: CopySnapshot] = [:]
        remaining.reserveCapacity(snapshot.children.count)
        for child in snapshot.children {
            try deadlineBudget.check(cancellation)
            guard remaining.updateValue(child, forKey: Data(child.name.utf8)) == nil else {
                throw FilesError(.invalidSource, detail: "A selected folder changed during the copy")
            }
        }
        try source.entries { entry in
            try deadlineBudget.check(cancellation)
            if entry.metadata?.isLink == true {
                throw FilesError(.unsafePath, detail: "A selected item became a symbolic link")
            }
            guard let childMetadata = entry.metadata,
                let child = remaining.removeValue(forKey: Data(entry.name.utf8)),
                sameEntry(childMetadata, child.metadata)
            else {
                throw FilesError(.invalidSource, detail: "A selected folder changed during the copy")
            }
            try copy(
                child, from: source, to: target, as: child.name, cancellation: cancellation,
                deadlineBudget: deadlineBudget)
        }
        guard remaining.isEmpty else {
            throw FilesError(.invalidSource, detail: "A selected folder changed during the copy")
        }
        guard try sourceParent.stat(snapshot.name).map({ sameEntry($0, snapshot.metadata) }) == true else {
            throw FilesError(.invalidSource, detail: "A selected folder changed during the copy")
        }
    }
}

private func copyFile(
    _ snapshot: CopySnapshot,
    from sourceParent: LocalDirectory,
    to destinationParent: LocalDirectory,
    as destinationName: String,
    cancellation: LocalCancellation,
    budget: LocalCopyBudget
) throws {
    let sourceFD = try sourceParent.openFileReadOnly(snapshot.name)
    defer { Darwin.close(sourceFD) }
    guard descriptorMatches(sourceFD, snapshot.metadata) else {
        throw FilesError(.invalidSource, detail: "A selected file changed during the copy")
    }

    let sourceIdentity = try identity(sourceFD)
    let protectedFlags =
        UInt32(UF_IMMUTABLE) | UInt32(UF_APPEND)
        | UInt32(SF_IMMUTABLE) | UInt32(SF_APPEND)
    let cloneAllowed = (sourceIdentity.flags & protectedFlags) == 0
    let cloned =
        cloneAllowed
        ? destinationName.withCString { targetName in
            fclonefileat(sourceFD, destinationParent.descriptor, targetName, UInt32(CLONE_NOOWNERCOPY))
        }
        : -1
    if cloned == 0 {
        try budget.check(cancellation)
        guard let copied = try destinationParent.stat(destinationName), copied.kind == .regularFile,
            copied.size == snapshot.metadata.size
        else {
            throw FilesError(.invalidSource, detail: "A selected file changed during the copy")
        }
        guard try sourceParent.stat(snapshot.name).map({ sameEntry($0, snapshot.metadata) }) == true else {
            throw FilesError(.invalidSource, detail: "A selected file changed during the copy")
        }
        return
    }

    let cloneError = cloneAllowed ? errno : ENOTSUP
    guard cloneCanFallBack(cloneError) else {
        throw fileSystemError("Could not clone a selected file", errno: cloneError)
    }
    let targetFD = try destinationParent.createFile(destinationName)
    defer { Darwin.close(targetFD) }
    try streamFile(
        sourceFD, to: targetFD, expectedSize: snapshot.metadata.size, budget: budget,
        cancellation: cancellation)
    guard try sourceParent.stat(snapshot.name).map({ sameEntry($0, snapshot.metadata) }) == true else {
        throw FilesError(.invalidSource, detail: "A selected file changed during the copy")
    }
}

private func streamFile(
    _ sourceFD: Int32,
    to destinationFD: Int32,
    expectedSize: UInt64,
    budget: LocalCopyBudget,
    cancellation: LocalCancellation
) throws {
    var copied: UInt64 = 0
    var buffer = [UInt8](repeating: 0, count: 128 * 1_024)
    while true {
        try budget.check(cancellation)
        let count = buffer.withUnsafeMutableBytes { bytes in
            Darwin.read(sourceFD, bytes.baseAddress, bytes.count)
        }
        if count < 0 {
            if errno == EINTR { continue }
            throw fileSystemError("Could not read a selected file", errno: errno)
        }
        if count == 0 { break }
        let amount = UInt64(count)
        let total = copied.addingReportingOverflow(amount)
        guard !total.overflow, total.partialValue <= expectedSize else {
            throw FilesError(.invalidSource, detail: "A selected file grew during the copy")
        }
        copied = total.partialValue
        var offset = 0
        while offset < count {
            try budget.check(cancellation)
            let written = buffer.withUnsafeBytes { bytes in
                Darwin.write(destinationFD, bytes.baseAddress!.advanced(by: offset), count - offset)
            }
            if written < 0 {
                if errno == EINTR { continue }
                throw fileSystemError("Could not write a copied file", errno: errno)
            }
            guard written > 0 else {
                throw FilesError(.failed, detail: "Could not finish writing a copied file")
            }
            offset += written
        }
    }
    guard copied == expectedSize else {
        throw FilesError(.invalidSource, detail: "A selected file changed during the copy")
    }
    guard fsync(destinationFD) == 0 else {
        throw fileSystemError("Could not finish writing a copied file", errno: errno)
    }
}

func commitImport(
    _ names: [String],
    from staging: LocalDirectory,
    to destination: LocalDirectory,
    cancellation: LocalCancellation,
    budget: LocalCopyBudget,
    preserveStaging: (Bool) -> Void = { _ in }
) throws {
    var committed: [CommittedCopy] = []
    do {
        for name in names {
            try budget.check(cancellation)
            guard let metadata = try staging.stat(name) else {
                throw FilesError(.failed, detail: "A staged item disappeared before it was imported")
            }
            try staging.renameExclusive(name, to: destination, destinationName: name)
            committed.append(CommittedCopy(name: name, device: metadata.device, inode: metadata.inode))
        }
        try budget.check(cancellation)
    } catch {
        var rollbackFailed = false
        for item in committed.reversed() {
            do {
                guard let current = try destination.stat(item.name),
                    current.device == item.device, current.inode == item.inode
                else {
                    rollbackFailed = true
                    continue
                }
                try destination.renameExclusive(item.name, to: staging, destinationName: item.name)
            } catch {
                rollbackFailed = true
            }
        }
        let original = error as? FilesError ?? FilesError(.failed, detail: error.localizedDescription)
        if rollbackFailed {
            preserveStaging(true)
            throw FilesError(
                .failed,
                detail: "The import failed and some staged items need manual recovery. \(original.detail)"
            )
        }
        preserveStaging(false)
        throw original
    }
}

private func rejectDestinationInsideSource(
    _ metadata: LocalEntryMetadata,
    sourceName: String,
    sourceParent: LocalDirectory,
    destination: LocalDirectory
) throws {
    guard metadata.kind == .directory else { return }
    let source = try sourceParent.openDirectory(sourceName)
    let sourceIdentity = try identity(source.descriptor)
    var currentFD = dup(destination.descriptor)
    guard currentFD >= 0 else {
        throw fileSystemError("Could not inspect the import destination", errno: errno)
    }
    defer { Darwin.close(currentFD) }
    while true {
        let currentIdentity = try identity(currentFD)
        if currentIdentity.device == sourceIdentity.device && currentIdentity.inode == sourceIdentity.inode {
            throw FilesError(.invalidSource, detail: "A folder cannot be imported into itself")
        }
        let parentFD = openat(currentFD, "..", O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
        guard parentFD >= 0 else {
            throw fileSystemError("Could not inspect the import destination", errno: errno)
        }
        let parentIdentity: DescriptorIdentity
        do {
            parentIdentity = try identity(parentFD)
        } catch {
            Darwin.close(parentFD)
            throw error
        }
        if parentIdentity.device == currentIdentity.device && parentIdentity.inode == currentIdentity.inode {
            Darwin.close(parentFD)
            return
        }
        Darwin.close(currentFD)
        currentFD = parentFD
    }
}

func makeStaging(in parent: LocalDirectory, prefix: String) throws -> StagingDirectory {
    for _ in 0..<8 {
        let name = "\(prefix)\(UUID().uuidString.lowercased())"
        do {
            let directory = try parent.mkdir(name, mode: 0o700)
            let identity = try identity(directory.descriptor)
            return StagingDirectory(
                name: name, directory: directory,
                device: identity.device, inode: identity.inode)
        } catch let error as FilesError where error.code == .alreadyExists {
            continue
        }
    }
    throw FilesError(.failed, detail: "Could not create a private staging folder")
}

func removeOwnedStaging(_ staging: StagingDirectory, from parent: LocalDirectory) {
    guard let current = try? parent.stat(staging.name),
        current.device == staging.device, current.inode == staging.inode
    else {
        return
    }
    try? parent.removeTree(staging.name)
}

private func validateRawCopyName(_ name: String) throws {
    _ = try LocalName.validate(name)
    guard name.utf8.count <= 255,
        !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control })
    else {
        throw FilesError(.invalidName, detail: "The selected item has an invalid name")
    }
}

private func copyStemAndExtension(_ name: String, isDirectory: Bool) -> (String, String) {
    let scalars = name.unicodeScalars
    guard !isDirectory, let dot = scalars.lastIndex(of: "."), dot != scalars.startIndex else {
        return (name, "")
    }
    let afterDot = scalars.index(after: dot)
    guard afterDot < scalars.endIndex else { return (name, "") }
    return (String(scalars[..<dot]), String(scalars[dot...]))
}

private func sameEntry(_ lhs: LocalEntryMetadata, _ rhs: LocalEntryMetadata) -> Bool {
    lhs.kind == rhs.kind && lhs.isSameEntry(as: rhs) && lhs.size == rhs.size && lhs.modified == rhs.modified
}

private func descriptorMatches(_ descriptor: Int32, _ metadata: LocalEntryMetadata) -> Bool {
    guard let current = try? identity(descriptor) else { return false }
    return current.device == metadata.device && current.inode == metadata.inode && current.size == metadata.size
        && current.isRegularFile
}

private func identity(_ descriptor: Int32) throws -> DescriptorIdentity {
    var status = stat()
    guard fstat(descriptor, &status) == 0 else {
        throw fileSystemError("Could not inspect a copied item", errno: errno)
    }
    return DescriptorIdentity(
        device: status.st_dev,
        inode: status.st_ino,
        size: status.st_size < 0 ? 0 : UInt64(status.st_size),
        flags: status.st_flags,
        isRegularFile: (status.st_mode & S_IFMT) == S_IFREG
    )
}

private struct DescriptorIdentity {
    let device: dev_t
    let inode: ino_t
    let size: UInt64
    let flags: UInt32
    let isRegularFile: Bool
}

private func cloneCanFallBack(_ error: Int32) -> Bool {
    error == EXDEV || error == ENOTSUP || error == EINVAL || error == ENOSYS
}

private func fileSystemError(_ message: String, errno code: Int32) -> FilesError {
    FilesError(.failed, detail: "\(message) (POSIX error \(code))")
}
