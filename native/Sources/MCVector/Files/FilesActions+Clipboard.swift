// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore

extension FilesModel {
    /// Whether the general pasteboard contains one or more file URLs.
    var canPaste: Bool { !Self.fileURLs(from: .general).isEmpty }

    /// Copies selected managed entries as file URLs for Finder and other apps.
    /// A newline-separated name list remains available to apps that only read text.
    func copyItems(_ names: Set<String>) {
        let sorted = names.sorted()
        guard !sorted.isEmpty else { return }

        let urls: [URL]
        do throws(CoreError) {
            urls = try sorted.map { (name: String) throws(CoreError) -> URL in
                try CoreClient.fileEntryURL(serverID: serverID, relative: relative(name))
            }
        } catch {
            feedback?.showError(L10n.optional("native.files.copyItems") ?? "Copy Items", message: error.uiText)
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let objects: [NSPasteboardWriting] = urls.map { $0 as NSURL }
        let wroteURLs = pasteboard.writeObjects(objects)
        pasteboard.setString(sorted.joined(separator: "\n"), forType: .string)
        guard wroteURLs else {
            feedback?.showError(
                L10n.optional("native.files.copyItems") ?? "Copy Items",
                message: L10n.t("native.files.copyItemsFailed")
            )
            return
        }
    }

    /// Imports external files or copies/moves entries from this server into the
    /// current folder. Internal moves into the same folder are no-ops.
    func paste(move: Bool) async {
        let urls = Self.fileURLs(from: .general)
        guard !urls.isEmpty, !isBusy else { return }

        let folder = path
        let destination = folder.joined(separator: "/")
        let subject = Self.subject(urls.map(\.lastPathComponent))
        let activityID = beginClipboardActivity(L10n.t("native.files.activity.pasting", ["subject": subject]))

        let rootURL: URL
        let destinationURL: URL
        var existingNames: Set<String>
        do throws(CoreError) {
            rootURL = try CoreClient.fileEntryURL(serverID: serverID, relative: "")
            destinationURL = try CoreClient.fileEntryURL(serverID: serverID, relative: destination)
            let listed = try await CoreClient.listFiles(serverID: serverID, relative: destination)
            existingNames = Set(listed.map(\.name))
        } catch {
            failClipboardActivity(activityID, L10n.t("files.toast.uploadFailed"), error)
            return
        }

        guard !urls.contains(where: { Self.destinationIsInsideSource(destinationURL, sourceURL: $0) }) else {
            if activity?.id == activityID { activity = nil }
            feedback?.showError(
                L10n.optional("native.files.paste") ?? "Paste",
                message: L10n.t("native.files.pasteIntoDescendant")
            )
            return
        }

        let suffix = L10n.optional("native.files.copySuffix") ?? "copy"
        let internalSources = urls.compactMap { url -> (url: URL, relative: String)? in
            guard let path = Self.relativePath(of: url, inside: rootURL) else { return nil }
            return (url, path)
        }
        let externalURLs = urls.filter { Self.relativePath(of: $0, inside: rootURL) == nil }
        var undoItems: [ClipboardUndoItem] = []
        var selectedNames = Set<String>()
        var firstFailure: CoreError?

        if move {
            for item in internalSources {
                let moved = await movePasteSource(
                    item.relative, folder: folder, destination: destination, existingNames: &existingNames,
                    suffix: suffix)
                undoItems.append(contentsOf: moved.undoItems)
                if let name = moved.selectedName { selectedNames.insert(name) }
                firstFailure = firstFailure ?? moved.failure
            }
        }

        let copyURLs = move ? externalURLs : urls
        if !copyURLs.isEmpty {
            let result = await copyPasteURLs(
                copyURLs,
                folder: folder,
                destination: destination,
                existingNames: &existingNames,
                suffix: suffix
            )
            undoItems.append(contentsOf: result.undoItems)
            selectedNames.formUnion(result.selectedNames)
            firstFailure = firstFailure ?? result.failure
        }

        await finishPaste(
            activityID, move: move, undoItems: undoItems, selectedNames: selectedNames, folder: folder,
            rootURL: rootURL, failure: firstFailure)
    }

    /// Moves one entry of this server into `folder` for ⌥⌘V, renaming it
    /// first when the name is taken there (and back when the move fails).
    /// From the same folder it only stays selected.
    private func movePasteSource(
        _ relative: String, folder: [String], destination: String, existingNames: inout Set<String>,
        suffix: String
    ) async -> (undoItems: [ClipboardUndoItem], selectedName: String?, failure: CoreError?) {
        let sourceParts = relative.split(separator: "/").map(String.init)
        guard let sourceName = sourceParts.last else { return ([], nil, nil) }
        let sourceParent = Array(sourceParts.dropLast())
        guard sourceParent != folder else { return ([], sourceName, nil) }
        let targetName = Self.pasteName(for: sourceName, existing: existingNames, suffix: suffix)
        let originalURL: URL
        do throws(CoreError) {
            originalURL = try CoreClient.fileEntryURL(serverID: serverID, relative: relative)
        } catch {
            return ([], nil, error)
        }

        var sourceRelative = relative
        if targetName != sourceName {
            do throws(CoreError) {
                try await CoreClient.renameFileEntry(serverID: serverID, relative: relative, newName: targetName)
                sourceRelative = (sourceParent + [targetName]).joined(separator: "/")
            } catch {
                return ([], nil, error)
            }
        }

        do throws(CoreError) {
            let destinationRelative = (folder + [targetName]).joined(separator: "/")
            let finalURL = try CoreClient.fileEntryURL(serverID: serverID, relative: destinationRelative)
            try await CoreClient.moveFileEntries(
                serverID: serverID, entries: [sourceRelative], destination: destination)
            existingNames.insert(targetName)
            return ([.move(source: originalURL, destination: finalURL)], targetName, nil)
        } catch {
            guard sourceRelative != relative else { return ([], nil, error) }
            do throws(CoreError) {
                try await CoreClient.renameFileEntry(
                    serverID: serverID, relative: sourceRelative, newName: sourceName)
                return ([], nil, error)
            } catch let renameError {
                // Left renamed: undo can still put it back under its own name.
                let renamedURL = try? CoreClient.fileEntryURL(serverID: serverID, relative: sourceRelative)
                return (renamedURL.map { [.move(source: originalURL, destination: $0)] } ?? [], nil, renameError)
            }
        }
    }

    /// Ends a paste: registers its undo, selects what landed, and reports
    /// the first failure.
    private func finishPaste(
        _ activityID: UUID, move: Bool, undoItems: [ClipboardUndoItem], selectedNames: Set<String>,
        folder: [String], rootURL: URL, failure: CoreError?
    ) async {
        let failedTitle = L10n.t(move ? "files.toast.moveFailed" : "files.toast.uploadFailed")
        guard !undoItems.isEmpty else {
            if let failure {
                failClipboardActivity(activityID, failedTitle, failure)
            } else {
                if activity?.id == activityID { activity = nil }
                if !selectedNames.isEmpty { await selectClipboardNames(selectedNames, in: folder) }
            }
            return
        }

        registerPasteUndo(undoItems, rootURL: rootURL)
        await selectClipboardNames(selectedNames, in: folder)
        finishClipboardActivity(
            activityID,
            L10n.t("native.files.activity.created", ["subject": Self.subject(Array(selectedNames).sorted())]))
        if let failure { feedback?.showError(failedTitle, message: failure.uiText) }
    }

    /// Creates a uniquely named folder, moves the current selection into it,
    /// selects it, then opens the same prompt used by the existing rename action.
    func newFolderWithSelection(_ names: Set<String>) async {
        let selected = names.sorted()
        guard !selected.isEmpty, !isBusy else { return }

        let folder = path
        let parent = folder.joined(separator: "/")
        let folderTitle = L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items"
        let folderName: String
        let rootURL: URL
        let folderURL: URL
        do throws(CoreError) {
            let listed = try await CoreClient.listFiles(serverID: serverID, relative: parent)
            folderName = Self.uniqueFolderName(for: folderTitle, existing: Set(listed.map(\.name)))
            rootURL = try CoreClient.fileEntryURL(serverID: serverID, relative: "")
            try await CoreClient.createFileEntry(
                serverID: serverID, parent: parent, name: folderName, isDirectory: true)
            folderURL = try CoreClient.fileEntryURL(
                serverID: serverID, relative: (folder + [folderName]).joined(separator: "/"))
        } catch {
            feedback?.showError(L10n.t("files.toast.createFailed"), message: error.uiText)
            return
        }

        let destination = (folder + [folderName]).joined(separator: "/")
        var moved: [(source: URL, destination: URL)] = []
        var firstFailure: CoreError?
        for name in selected {
            let relativeSource = (folder + [name]).joined(separator: "/")
            do throws(CoreError) {
                let sourceURL = try CoreClient.fileEntryURL(serverID: serverID, relative: relativeSource)
                let destinationURL = try CoreClient.fileEntryURL(
                    serverID: serverID, relative: (folder + [folderName, name]).joined(separator: "/"))
                try await CoreClient.moveFileEntries(
                    serverID: serverID, entries: [relativeSource], destination: destination)
                moved.append((sourceURL, destinationURL))
            } catch {
                firstFailure = firstFailure ?? error
            }
        }

        guard !moved.isEmpty else {
            do {
                try FilesUndoOperations.removeEmptyDirectory(at: folderURL, root: rootURL)
            } catch {
                recordEmptyFolderUndo(folderURL: folderURL, rootURL: rootURL)
                await selectClipboardNames([folderName], in: folder)
                feedback?.showError(L10n.t("files.toast.createFailed"), message: error.localizedDescription)
                return
            }
            feedback?.showError(
                L10n.t("files.toast.moveFailed"),
                message: firstFailure?.uiText ?? L10n.t("files.toast.moveFailed")
            )
            return
        }

        registerFolderUndo(folderURL: folderURL, entries: moved, rootURL: rootURL)
        await selectClipboardNames([folderName], in: folder)
        await rename(folderName)
        if let firstFailure {
            feedback?.showError(L10n.t("files.toast.moveFailed"), message: firstFailure.uiText)
        }
    }

    /// Returns `name` unchanged when it is available; otherwise adds Finder's
    /// localized copy suffix before the extension and numbers later collisions.
    nonisolated static func pasteName(for name: String, existing: Set<String>, suffix: String) -> String {
        guard existing.contains(name) else { return name }

        let pathName = name as NSString
        let pathExtension = pathName.pathExtension
        let isSingleDotfile = name.hasPrefix(".") && !name.dropFirst().contains(".")
        let hasExtension = !pathExtension.isEmpty && !isSingleDotfile && !pathName.deletingPathExtension.isEmpty
        let base = hasExtension ? pathName.deletingPathExtension : name
        let extensionSuffix = hasExtension ? ".\(pathExtension)" : ""

        var number = 1
        while true {
            let copyLabel = number == 1 ? suffix : "\(suffix) \(number)"
            let candidate = "\(base) \(copyLabel)\(extensionSuffix)"
            if !existing.contains(candidate) { return candidate }
            number += 1
        }
    }

    nonisolated private static func uniqueFolderName(for name: String, existing: Set<String>) -> String {
        guard existing.contains(name) else { return name }
        var number = 2
        while existing.contains("\(name) \(number)") { number += 1 }
        return "\(name) \(number)"
    }

    private func copyPasteURLs(
        _ urls: [URL],
        folder: [String],
        destination: String,
        existingNames: inout Set<String>,
        suffix: String
    ) async -> (undoItems: [ClipboardUndoItem], selectedNames: Set<String>, failure: CoreError?) {
        let stagingName = ".mcvector-paste-\(UUID().uuidString)"
        let staging = (folder + [stagingName]).joined(separator: "/")
        do throws(CoreError) {
            try await CoreClient.createFileEntry(
                serverID: serverID, parent: folder.joined(separator: "/"), name: stagingName, isDirectory: true)
        } catch {
            return ([], [], error)
        }

        var undoItems: [ClipboardUndoItem] = []
        var selectedNames = Set<String>()
        var firstFailure: CoreError?
        for url in urls {
            let sourceName = url.lastPathComponent
            let targetName = Self.pasteName(for: sourceName, existing: existingNames, suffix: suffix)
            var stagedRelative = (folder + [stagingName, sourceName]).joined(separator: "/")
            do throws(CoreError) {
                _ = try await CoreClient.importFileEntries(serverID: serverID, destination: staging, sources: [url])
                if targetName != sourceName {
                    try await CoreClient.renameFileEntry(
                        serverID: serverID, relative: stagedRelative, newName: targetName)
                    stagedRelative = (folder + [stagingName, targetName]).joined(separator: "/")
                }
                let targetRelative = (folder + [targetName]).joined(separator: "/")
                let targetURL = try CoreClient.fileEntryURL(serverID: serverID, relative: targetRelative)
                try await CoreClient.moveFileEntries(
                    serverID: serverID, entries: [stagedRelative], destination: destination)
                undoItems.append(.copy(ClipboardCopyUndoState(destination: targetURL)))
                selectedNames.insert(targetName)
                existingNames.insert(targetName)
            } catch {
                firstFailure = firstFailure ?? error
            }
        }

        do throws(CoreError) {
            try await CoreClient.deleteFileEntries(serverID: serverID, entries: [staging])
        } catch {
            firstFailure = firstFailure ?? error
        }
        return (undoItems, selectedNames, firstFailure)
    }

    private func registerPasteUndo(_ items: [ClipboardUndoItem], rootURL: URL) {
        guard !items.isEmpty else { return }
        recordFileUndo(
            actionName: L10n.t("native.files.paste"),
            undo: { try ClipboardUndo.performUndo(items, rootURL: rootURL) },
            redo: { try ClipboardUndo.performRedo(items, rootURL: rootURL) }
        )
    }

    private func registerFolderUndo(
        folderURL: URL,
        entries: [(source: URL, destination: URL)],
        rootURL: URL
    ) {
        recordFileUndo(
            actionName: L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items",
            undo: { try ClipboardUndo.undoFolder(folderURL: folderURL, entries: entries, rootURL: rootURL) },
            redo: { try ClipboardUndo.redoFolder(folderURL: folderURL, entries: entries, rootURL: rootURL) }
        )
    }

    private func recordEmptyFolderUndo(folderURL: URL, rootURL: URL) {
        recordFileUndo(
            actionName: L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items",
            undo: { try FilesUndoOperations.removeEmptyDirectory(at: folderURL, root: rootURL) },
            redo: { try FilesUndoOperations.createDirectory(at: folderURL, root: rootURL) }
        )
    }

    private func beginClipboardActivity(_ message: String) -> UUID {
        let next = FileActivity(anchor: .folder, message: message, state: .running)
        activity = next
        return next.id
    }

    private func finishClipboardActivity(_ id: UUID, _ message: String) {
        guard activity?.id == id else { return }
        activity?.state = .done
        activity?.message = message
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            if activity?.id == id { activity = nil }
        }
    }

    private func failClipboardActivity(_ id: UUID, _ title: String, _ error: CoreError) {
        if activity?.id == id { activity = nil }
        feedback?.showError(title, message: error.uiText)
    }

    private func selectClipboardNames(_ names: Set<String>, in folder: [String]) async {
        guard folder == path else { return }
        await reload()
        guard folder == path else { return }
        selection = names
    }

    private static func subject(_ names: [String]) -> String {
        names.count == 1
            ? L10n.t("native.files.quoted", ["name": names[0]])
            : L10n.t("native.files.itemCount", ["count": names.count])
    }

    private static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let objects =
            pasteboard.readObjects(
                forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []
        var seen = Set<String>()
        return objects.map { $0 as URL }.filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private static func relativePath(of url: URL, inside rootURL: URL) -> String? {
        guard url.isFileURL, rootURL.isFileURL else { return nil }
        let root = rootURL.standardizedFileURL.pathComponents
        let candidate = url.standardizedFileURL.pathComponents
        guard candidate.count > root.count, candidate.prefix(root.count).elementsEqual(root) else { return nil }
        let parts = candidate.dropFirst(root.count)
        guard !parts.isEmpty, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
        return parts.joined(separator: "/")
    }

    private static func destinationIsInsideSource(_ destinationURL: URL, sourceURL: URL) -> Bool {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory), isDirectory.boolValue
        else { return false }
        let source = sourceURL.standardizedFileURL.pathComponents
        let destination = destinationURL.standardizedFileURL.pathComponents
        return destination.count >= source.count && destination.prefix(source.count).elementsEqual(source)
    }
}

@MainActor
private final class ClipboardCopyUndoState {
    let destination: URL
    var trashedURL: URL?

    init(destination: URL) { self.destination = destination }
}

@MainActor
private enum ClipboardUndoItem {
    case copy(ClipboardCopyUndoState)
    case move(source: URL, destination: URL)
}

@MainActor
private enum ClipboardUndo {
    static func performUndo(_ items: [ClipboardUndoItem], rootURL: URL) throws {
        try preflightUndo(items)
        var completed: [ClipboardUndoItem] = []
        do {
            for item in items.reversed() {
                switch item {
                case .copy(let state):
                    guard state.trashedURL == nil else { throw destinationChanged() }
                    state.trashedURL = try FilesUndoOperations.trashEntry(at: state.destination, root: rootURL)
                case .move(let source, let destination):
                    try FilesUndoOperations.moveEntry(source: destination, destination: source, root: rootURL)
                }
                completed.append(item)
            }
        } catch {
            let operationError = error
            let rollbackError = rollbackUndo(completed, rootURL: rootURL)
            if let rollbackError {
                throw combinedError(operationError, rollbackError)
            }
            throw operationError
        }
    }

    static func performRedo(_ items: [ClipboardUndoItem], rootURL: URL) throws {
        try preflightRedo(items)
        var completed: [ClipboardUndoItem] = []
        do {
            for item in items {
                switch item {
                case .copy(let state):
                    guard let trashedURL = state.trashedURL else { throw missingEntry() }
                    try FilesUndoOperations.restoreTrashItem(from: trashedURL, to: state.destination, root: rootURL)
                    state.trashedURL = nil
                case .move(let source, let destination):
                    try FilesUndoOperations.moveEntry(source: source, destination: destination, root: rootURL)
                }
                completed.append(item)
            }
        } catch {
            let operationError = error
            let rollbackError = rollbackRedo(completed, rootURL: rootURL)
            if let rollbackError {
                throw combinedError(operationError, rollbackError)
            }
            throw operationError
        }
    }

    static func undoFolder(
        folderURL: URL,
        entries: [(source: URL, destination: URL)],
        rootURL: URL
    ) throws {
        let reverse = entries.map { (source: $0.destination, destination: $0.source) }
        try preflightMoves(reverse)
        try moveEntries(reverse, rootURL: rootURL)
        do {
            let children = try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
            guard children.isEmpty else { throw folderNotEmpty() }
            try FilesUndoOperations.removeEmptyDirectory(at: folderURL, root: rootURL)
        } catch {
            let operationError = error
            do { try moveEntries(entries, rootURL: rootURL) } catch { throw combinedError(operationError, error) }
            throw operationError
        }
    }

    static func redoFolder(
        folderURL: URL,
        entries: [(source: URL, destination: URL)],
        rootURL: URL
    ) throws {
        try preflightMoves(entries)
        try FilesUndoOperations.createDirectory(at: folderURL, root: rootURL)
        do {
            try moveEntries(entries, rootURL: rootURL)
        } catch {
            let operationError = error
            do {
                let children = try FileManager.default.contentsOfDirectory(atPath: folderURL.path)
                if children.isEmpty { try FilesUndoOperations.removeEmptyDirectory(at: folderURL, root: rootURL) }
            } catch {
                throw cleanupError(operationError, error)
            }
            throw operationError
        }
    }

    private static func preflightUndo(_ items: [ClipboardUndoItem]) throws {
        for item in items {
            switch item {
            case .copy(let state):
                guard state.trashedURL == nil, exists(state.destination) else { throw missingEntry() }
            case .move(let source, let destination):
                guard exists(destination), !exists(source) else { throw destinationChanged() }
            }
        }
    }

    private static func preflightRedo(_ items: [ClipboardUndoItem]) throws {
        for item in items {
            switch item {
            case .copy(let state):
                guard let trashedURL = state.trashedURL,
                    exists(trashedURL), !exists(state.destination)
                else { throw destinationChanged() }
            case .move(let source, let destination):
                guard exists(source), !exists(destination) else { throw destinationChanged() }
            }
        }
    }

    private static func rollbackUndo(_ completed: [ClipboardUndoItem], rootURL: URL) -> Error? {
        for item in completed.reversed() {
            do {
                switch item {
                case .copy(let state):
                    guard let trashedURL = state.trashedURL else { throw missingEntry() }
                    try FilesUndoOperations.restoreTrashItem(from: trashedURL, to: state.destination, root: rootURL)
                    state.trashedURL = nil
                case .move(let source, let destination):
                    try FilesUndoOperations.moveEntry(source: source, destination: destination, root: rootURL)
                }
            } catch { return error }
        }
        return nil
    }

    private static func rollbackRedo(_ completed: [ClipboardUndoItem], rootURL: URL) -> Error? {
        for item in completed.reversed() {
            do {
                switch item {
                case .copy(let state):
                    guard state.trashedURL == nil else { throw destinationChanged() }
                    state.trashedURL = try FilesUndoOperations.trashEntry(at: state.destination, root: rootURL)
                case .move(let source, let destination):
                    try FilesUndoOperations.moveEntry(source: destination, destination: source, root: rootURL)
                }
            } catch { return error }
        }
        return nil
    }

    private static func preflightMoves(_ moves: [(source: URL, destination: URL)]) throws {
        for move in moves where !exists(move.source) || exists(move.destination) { throw destinationChanged() }
    }

    private static func moveEntries(_ moves: [(source: URL, destination: URL)], rootURL: URL) throws {
        try preflightMoves(moves)
        var completed: [(source: URL, destination: URL)] = []
        do {
            for move in moves {
                try FilesUndoOperations.moveEntry(source: move.source, destination: move.destination, root: rootURL)
                completed.append(move)
            }
        } catch {
            let operationError = error
            for move in completed.reversed() {
                do {
                    try FilesUndoOperations.moveEntry(source: move.destination, destination: move.source, root: rootURL)
                } catch {
                    throw combinedError(operationError, error)
                }
            }
            throw operationError
        }
    }

    private static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private static func folderNotEmpty() -> NSError {
        NSError(
            domain: "MCVector.FilesClipboardUndo", code: 5,
            userInfo: [NSLocalizedDescriptionKey: L10n.t("native.files.undo.folderNotEmpty")]
        )
    }

    private static func missingEntry() -> NSError {
        NSError(
            domain: "MCVector.FilesClipboardUndo", code: 6,
            userInfo: [NSLocalizedDescriptionKey: L10n.t("native.files.undo.entryMissing")]
        )
    }

    private static func destinationChanged() -> NSError {
        NSError(
            domain: "MCVector.FilesClipboardUndo", code: 7,
            userInfo: [NSLocalizedDescriptionKey: L10n.t("native.files.undo.pathChanged")]
        )
    }

    private static func combinedError(_ operationError: Error, _ rollbackError: Error) -> NSError {
        NSError(
            domain: "MCVector.FilesClipboardUndo", code: 8,
            userInfo: [
                NSLocalizedDescriptionKey: L10n.t(
                    "native.files.undo.rollbackFailed",
                    [
                        "operation": operationError.localizedDescription,
                        "rollback": rollbackError.localizedDescription,
                    ])
            ]
        )
    }

    private static func cleanupError(_ operationError: Error, _ cleanupError: Error) -> NSError {
        NSError(
            domain: "MCVector.FilesClipboardUndo", code: 9,
            userInfo: [
                NSLocalizedDescriptionKey: L10n.t(
                    "native.files.undo.folderCleanupFailed",
                    [
                        "operation": operationError.localizedDescription,
                        "cleanup": cleanupError.localizedDescription,
                    ])
            ]
        )
    }
}
