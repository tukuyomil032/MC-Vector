// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Darwin
import Foundation
import ObjectiveC

@MainActor
private final class FilesUndoCoordinator: NSObject {
    let manager = UndoManager()
}

@MainActor
private enum FilesUndoAssociation {
    static let key = NSObject()
}

/// Synchronous, path-checked operations used by the Files view's undo callbacks.
enum FilesUndoOperations {
    private enum OperationError: LocalizedError {
        case outsideRoot
        case missing
        case alreadyExists
        case symbolicLink
        case notDirectory
        case notEmpty
        case rollbackFailed
        case unsupportedEntry

        var errorDescription: String? {
            switch self {
            case .outsideRoot: L10n.t("native.files.undo.error.outsideRoot")
            case .missing: L10n.t("native.files.undo.error.missing")
            case .alreadyExists: L10n.t("native.files.undo.error.alreadyExists")
            case .symbolicLink: L10n.t("native.files.undo.error.symbolicLink")
            case .notDirectory: L10n.t("native.files.undo.error.notDirectory")
            case .notEmpty: L10n.t("native.files.undo.error.notEmpty")
            case .rollbackFailed: L10n.t("native.files.undo.error.rollbackFailed")
            case .unsupportedEntry: L10n.t("native.files.undo.error.unsupportedEntry")
            }
        }
    }

    private static var fileManager: FileManager { .default }

    static func moveEntry(source: URL, destination: URL, root: URL) throws {
        let source = try managedURL(source, root: root, mustExist: true)
        let destination = try managedURL(destination, root: root, mustExist: false)
        guard source != destination else { return }
        if isContained(destination, by: source) { throw OperationError.outsideRoot }
        try validateTree(at: source)
        try ensureDestinationDoesNotExist(destination, allowingSameItemAs: source)
        try fileManager.moveItem(at: source, to: destination)
    }

    static func moveEntries(_ moves: [(source: URL, destination: URL)], root: URL) throws {
        var checked: [(source: URL, destination: URL)] = []
        for move in moves {
            let source = try managedURL(move.source, root: root, mustExist: true)
            let destination = try managedURL(move.destination, root: root, mustExist: false)
            guard source != destination, !isContained(destination, by: source) else {
                throw OperationError.outsideRoot
            }
            try validateTree(at: source)
            try ensureDestinationDoesNotExist(destination, allowingSameItemAs: source)
            checked.append((source, destination))
        }

        var completed: [(source: URL, destination: URL)] = []
        do {
            for move in checked {
                try fileManager.moveItem(at: move.source, to: move.destination)
                completed.append(move)
            }
        } catch {
            var rollbackFailed = false
            for move in completed.reversed() {
                do {
                    try fileManager.moveItem(at: move.destination, to: move.source)
                } catch {
                    rollbackFailed = true
                }
            }
            if rollbackFailed { throw OperationError.rollbackFailed }
            throw error
        }
    }

    static func copyEntry(source: URL, destination: URL, root: URL) throws {
        let source = try managedURL(source, root: root, mustExist: true)
        let destination = try managedURL(destination, root: root, mustExist: false)
        if isContained(destination, by: source) { throw OperationError.outsideRoot }
        try copyTree(source: source, destination: destination)
    }

    static func copyExternalEntry(source: URL, destination: URL, root: URL) throws {
        guard source.isFileURL else { throw OperationError.unsupportedEntry }
        let source = source.standardizedFileURL
        try validateTree(at: source)
        let destination = try managedURL(destination, root: root, mustExist: false)
        try copyTree(source: source, destination: destination)
    }

    static func createDirectory(at url: URL, root: URL) throws {
        let destination = try managedURL(url, root: root, mustExist: false)
        try ensureDestinationDoesNotExist(destination)
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
    }

    static func removeCreatedEntry(at url: URL, root: URL) throws {
        let entry = try managedURL(url, root: root, mustExist: true)
        try validateTree(at: entry)
        let attributes = try existingAttributes(at: entry)
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            try removeEmptyDirectory(at: entry, root: root)
        } else {
            try fileManager.removeItem(at: entry)
        }
    }

    static func removeEmptyDirectory(at url: URL, root: URL) throws {
        let entry = try managedURL(url, root: root, mustExist: true)
        let attributes = try existingAttributes(at: entry)
        guard attributes[.type] as? FileAttributeType == .typeDirectory else {
            throw OperationError.notDirectory
        }
        guard try fileManager.contentsOfDirectory(at: entry, includingPropertiesForKeys: nil).isEmpty else {
            throw OperationError.notEmpty
        }
        var errorCode: Int32 = EINVAL
        let removed = entry.withUnsafeFileSystemRepresentation { path in
            guard let path else { return false }
            guard Darwin.rmdir(path) == 0 else {
                errorCode = errno
                return false
            }
            return true
        }
        guard removed == true else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errorCode))
        }
    }

    /// Moves a managed entry into Trash and returns the exact location supplied by macOS.
    static func trashEntry(at url: URL, root: URL) throws -> URL {
        let entry = try managedURL(url, root: root, mustExist: true)
        try validateTree(at: entry)
        var trashedURL: NSURL?
        try fileManager.trashItem(at: entry, resultingItemURL: &trashedURL)
        guard let trashedURL else { throw OperationError.missing }
        return trashedURL as URL
    }

    /// Restores only the captured Trash location to a safe managed destination.
    static func restoreTrashItem(from trashURL: URL, to destination: URL, root: URL) throws {
        guard trashURL.isFileURL else { throw OperationError.outsideRoot }
        let trashURL = trashURL.standardizedFileURL
        let root = try validatedRoot(root)
        guard trashURL != root, !isContained(trashURL, by: root), !isContained(root, by: trashURL) else {
            throw OperationError.outsideRoot
        }
        try validateTree(at: trashURL)
        let destination = try managedURL(destination, root: root, mustExist: false)
        try ensureDestinationDoesNotExist(destination)
        try fileManager.moveItem(at: trashURL, to: destination)
    }

    private static func copyTree(source: URL, destination: URL) throws {
        try validateTree(at: source)
        if isContained(destination, by: source) { throw OperationError.outsideRoot }
        try ensureDestinationDoesNotExist(destination)
        var createdDestination = false
        do {
            try copyTreeContents(source: source, destination: destination, createdDestination: &createdDestination)
        } catch {
            if createdDestination { try? fileManager.removeItem(at: destination) }
            throw error
        }
    }

    private static func copyTreeContents(source: URL, destination: URL, createdDestination: inout Bool) throws {
        let attributes = try existingAttributes(at: source)
        guard let type = attributes[.type] as? FileAttributeType else { throw OperationError.unsupportedEntry }
        switch type {
        case .typeDirectory:
            try fileManager.createDirectory(at: destination, withIntermediateDirectories: false)
            createdDestination = true
            let children = try fileManager.contentsOfDirectory(
                at: source, includingPropertiesForKeys: nil, options: [])
            for child in children {
                try copyTreeContents(
                    source: child,
                    destination: destination.appendingPathComponent(child.lastPathComponent, isDirectory: false),
                    createdDestination: &createdDestination)
            }
        case .typeRegular:
            try fileManager.copyItem(at: source, to: destination)
            createdDestination = true
        default:
            throw OperationError.unsupportedEntry
        }
    }

    private static func validateTree(at url: URL) throws {
        let attributes = try existingAttributes(at: url)
        guard let type = attributes[.type] as? FileAttributeType else { throw OperationError.unsupportedEntry }
        switch type {
        case .typeDirectory:
            for child in try fileManager.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [])
            {
                try validateTree(at: child)
            }
        case .typeRegular:
            break
        case .typeSymbolicLink:
            throw OperationError.symbolicLink
        default:
            throw OperationError.unsupportedEntry
        }
    }

    private static func managedURL(_ url: URL, root: URL, mustExist: Bool) throws -> URL {
        guard url.isFileURL else { throw OperationError.outsideRoot }
        let root = try validatedRoot(root)
        let candidate = url.standardizedFileURL
        guard isContained(candidate, by: root) else { throw OperationError.outsideRoot }

        let components = Array(candidate.pathComponents.dropFirst(root.pathComponents.count))
        guard !components.isEmpty else { throw OperationError.outsideRoot }

        var current = root
        for (index, component) in components.enumerated() {
            current.appendPathComponent(component)
            let isLeaf = index == components.count - 1
            guard let attributes = try attributesIfPresent(at: current) else {
                if isLeaf, !mustExist { return candidate }
                throw OperationError.missing
            }
            guard let type = attributes[.type] as? FileAttributeType else { throw OperationError.unsupportedEntry }
            guard type != .typeSymbolicLink else { throw OperationError.symbolicLink }
            if !isLeaf, type != .typeDirectory { throw OperationError.notDirectory }
        }
        return candidate
    }

    private static func validatedRoot(_ root: URL) throws -> URL {
        guard root.isFileURL else { throw OperationError.outsideRoot }
        let root = root.standardizedFileURL
        guard let attributes = try attributesIfPresent(at: root) else { throw OperationError.missing }
        guard let type = attributes[.type] as? FileAttributeType else { throw OperationError.unsupportedEntry }
        guard type != .typeSymbolicLink else { throw OperationError.symbolicLink }
        guard type == .typeDirectory else { throw OperationError.notDirectory }
        guard root.resolvingSymlinksInPath().standardizedFileURL == root else {
            throw OperationError.symbolicLink
        }
        return root
    }

    private static func isContained(_ candidate: URL, by root: URL) -> Bool {
        let candidateComponents = candidate.standardizedFileURL.pathComponents
        let rootComponents = root.standardizedFileURL.pathComponents
        return candidateComponents.count > rootComponents.count
            && candidateComponents.starts(with: rootComponents)
    }

    private static func ensureDestinationDoesNotExist(
        _ destination: URL, allowingSameItemAs source: URL? = nil
    ) throws {
        if (try attributesIfPresent(at: destination)) != nil {
            if let source,
                source.resolvingSymlinksInPath().standardizedFileURL
                    == destination.resolvingSymlinksInPath().standardizedFileURL
            {
                return
            }
            throw OperationError.alreadyExists
        }
        let parent = destination.deletingLastPathComponent()
        guard let attributes = try attributesIfPresent(at: parent) else { throw OperationError.missing }
        guard let type = attributes[.type] as? FileAttributeType, type == .typeDirectory else {
            throw OperationError.notDirectory
        }
    }

    private static func existingAttributes(at url: URL) throws -> [FileAttributeKey: Any] {
        guard let attributes = try attributesIfPresent(at: url) else { throw OperationError.missing }
        return attributes
    }

    private static func attributesIfPresent(at url: URL) throws -> [FileAttributeKey: Any]? {
        if (try? fileManager.destinationOfSymbolicLink(atPath: url.path)) != nil {
            return [.type: FileAttributeType.typeSymbolicLink]
        }
        do {
            return try fileManager.attributesOfItem(atPath: url.path)
        } catch {
            let error = error as NSError
            if error.domain == NSCocoaErrorDomain,
                [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code)
            {
                return nil
            }
            if error.domain == NSPOSIXErrorDomain, error.code == 2 { return nil }
            throw error
        }
    }
}

@MainActor
extension FilesModel {
    var undoManager: UndoManager { undoCoordinator.manager }
    var fileUndoManager: UndoManager { undoCoordinator.manager }

    /// Records a synchronous inverse pair for this server's Files view.
    func recordFileUndo(
        actionName: String,
        undo: @escaping @MainActor () throws -> Void,
        redo: @escaping @MainActor () throws -> Void
    ) {
        registerFileUndo(actionName: actionName, operation: undo, inverse: redo)
    }

    /// Records a create or Trash operation as a reversible move to and from Trash.
    func recordTrashToggleUndo(
        actionName: String, entry: URL, root: URL, initiallyInTrash: URL? = nil
    ) {
        let state = FilesUndoTrashState(trashedURL: initiallyInTrash)
        let toggle: @MainActor () throws -> Void = {
            if let trashedURL = state.trashedURL {
                try FilesUndoOperations.restoreTrashItem(from: trashedURL, to: entry, root: root)
                state.trashedURL = nil
            } else {
                state.trashedURL = try FilesUndoOperations.trashEntry(at: entry, root: root)
            }
        }
        recordFileUndo(actionName: actionName, undo: toggle, redo: toggle)
    }

    private var undoCoordinator: FilesUndoCoordinator {
        let key = Unmanaged.passUnretained(FilesUndoAssociation.key).toOpaque()
        if let coordinator = objc_getAssociatedObject(self, key) as? FilesUndoCoordinator {
            return coordinator
        }
        let coordinator = FilesUndoCoordinator()
        objc_setAssociatedObject(self, key, coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return coordinator
    }

    private func registerFileUndo(
        actionName: String,
        operation: @escaping @MainActor () throws -> Void,
        inverse: @escaping @MainActor () throws -> Void
    ) {
        fileUndoManager.registerUndo(withTarget: self) { model in
            do {
                try operation()
                model.registerFileUndo(actionName: actionName, operation: inverse, inverse: operation)
                Task { await model.reload() }
            } catch {
                model.feedback?.showError(
                    L10n.t("native.files.undoFailed"), message: error.localizedDescription)
            }
        }
        fileUndoManager.setActionName(actionName)
    }
}

@MainActor
private final class FilesUndoTrashState {
    var trashedURL: URL?

    init(trashedURL: URL?) {
        self.trashedURL = trashedURL
    }
}
