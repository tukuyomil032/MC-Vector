// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("Files undo")
struct FilesUndoTests {
    @Test @MainActor func undoAndRedoMoveTheEntrySynchronously() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("before.txt")
        let renamed = root.appendingPathComponent("after.txt")
        try Data("contents".utf8).write(to: original)
        try FilesUndoOperations.moveEntry(source: original, destination: renamed, root: root)

        let model = FilesModel(serverID: "undo-test-\(UUID().uuidString)")
        model.recordFileUndo(
            actionName: "Rename",
            undo: { try FilesUndoOperations.moveEntry(source: renamed, destination: original, root: root) },
            redo: { try FilesUndoOperations.moveEntry(source: original, destination: renamed, root: root) })

        model.undoManager.undo()
        #expect(FileManager.default.fileExists(atPath: original.path))
        #expect(!FileManager.default.fileExists(atPath: renamed.path))
        #expect(model.undoManager.canRedo)

        model.undoManager.redo()
        #expect(!FileManager.default.fileExists(atPath: original.path))
        #expect(try Data(contentsOf: renamed) == Data("contents".utf8))
        #expect(model.undoManager.canUndo)
    }

    @Test @MainActor func undoAndRedoMoveEntriesAcrossFolders() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let sourceFolder = root.appendingPathComponent("source", isDirectory: true)
        let destinationFolder = root.appendingPathComponent("destination", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceFolder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: destinationFolder, withIntermediateDirectories: false)
        let source = sourceFolder.appendingPathComponent("world.dat")
        let destination = destinationFolder.appendingPathComponent("world.dat")
        try Data("world".utf8).write(to: source)
        try FilesUndoOperations.moveEntries([(source: source, destination: destination)], root: root)

        let model = FilesModel(serverID: "undo-move-\(UUID().uuidString)")
        model.recordFileUndo(
            actionName: "Move",
            undo: {
                try FilesUndoOperations.moveEntries([(source: destination, destination: source)], root: root)
            },
            redo: {
                try FilesUndoOperations.moveEntries([(source: source, destination: destination)], root: root)
            })

        model.undoManager.undo()
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        model.undoManager.redo()
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try Data(contentsOf: destination) == Data("world".utf8))
    }

    @Test @MainActor func undoRunsGroupedActionsInReverseAndRedoReplaysThemForward() {
        let model = FilesModel(serverID: "undo-order-\(UUID().uuidString)")
        var events: [String] = []

        model.undoManager.beginUndoGrouping()
        model.recordFileUndo(
            actionName: "Move", undo: { events.append("undo first") }, redo: { events.append("redo first") })
        model.recordFileUndo(
            actionName: "Move", undo: { events.append("undo second") }, redo: { events.append("redo second") })
        model.undoManager.endUndoGrouping()

        model.undoManager.undo()
        #expect(events == ["undo second", "undo first"])
        model.undoManager.redo()
        #expect(events == ["undo second", "undo first", "redo first", "redo second"])
    }

    @Test @MainActor func failedUndoDoesNotRegisterARedo() {
        enum ExpectedFailure: Error { case missing }
        let model = FilesModel(serverID: "undo-failure-\(UUID().uuidString)")

        model.recordFileUndo(actionName: "Move", undo: { throw ExpectedFailure.missing }, redo: {})
        model.undoManager.undo()

        #expect(!model.undoManager.canRedo)
    }

    @Test func restoreTrashItemReturnsTheCapturedEntryWithoutOverwriting() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let simulatedTrash = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: simulatedTrash) }
        let trashed = simulatedTrash.appendingPathComponent("sample.txt")
        let destination = root.appendingPathComponent("sample.txt")
        try Data("trashed".utf8).write(to: trashed)

        try FilesUndoOperations.restoreTrashItem(from: trashed, to: destination, root: root)

        #expect(!FileManager.default.fileExists(atPath: trashed.path))
        #expect(try Data(contentsOf: destination) == Data("trashed".utf8))
    }

    @Test @MainActor func undoAndRedoRestoreTheExactCapturedTrashEntry() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let simulatedTrash = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: simulatedTrash) }
        let trashed = simulatedTrash.appendingPathComponent("captured.txt")
        let restored = root.appendingPathComponent("captured.txt")
        try Data("preserve me".utf8).write(to: trashed)
        let state = TestTrashState(trashed)
        let model = FilesModel(serverID: "undo-trash-\(UUID().uuidString)")
        model.recordFileUndo(
            actionName: "Move to Trash",
            undo: {
                guard let trashLocation = state.location else { throw TestFailure.missingTrashEntry }
                try FilesUndoOperations.restoreTrashItem(from: trashLocation, to: restored, root: root)
                state.location = nil
            },
            redo: {
                let nextTrashLocation = simulatedTrash.appendingPathComponent(UUID().uuidString)
                try FileManager.default.moveItem(at: restored, to: nextTrashLocation)
                state.location = nextTrashLocation
            })

        model.undoManager.undo()
        #expect(try Data(contentsOf: restored) == Data("preserve me".utf8))
        #expect(state.location == nil)
        model.undoManager.redo()
        #expect(!FileManager.default.fileExists(atPath: restored.path))
        #expect(state.location != nil)
    }

    @Test func managedMovesRejectOutsidePathsMissingSourcesAndOverwrites() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outside) }
        let source = root.appendingPathComponent("source.txt")
        let existingDestination = root.appendingPathComponent("destination.txt")
        try Data("source".utf8).write(to: source)
        try Data("keep".utf8).write(to: existingDestination)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: source, destination: outside.appendingPathComponent("outside.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: root.appendingPathComponent("missing.txt"),
                destination: root.appendingPathComponent("new.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(source: source, destination: existingDestination, root: root)
        }

        #expect(try Data(contentsOf: source) == Data("source".utf8))
        #expect(try Data(contentsOf: existingDestination) == Data("keep".utf8))
    }

    @Test func copyPreservesHiddenEntriesAndRemoveDoesNotDeleteNonEmptyDirectories() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source", isDirectory: true)
        let hidden = source.appendingPathComponent(".hidden")
        let copy = root.appendingPathComponent("copy", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        try Data("kept".utf8).write(to: hidden)

        try FilesUndoOperations.copyEntry(source: source, destination: copy, root: root)

        #expect(try Data(contentsOf: copy.appendingPathComponent(".hidden")) == Data("kept".utf8))
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.removeCreatedEntry(at: copy, root: root)
        }
        #expect(FileManager.default.fileExists(atPath: copy.appendingPathComponent(".hidden").path))
    }

    @Test func managedOperationsRejectSymbolicLinks() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let outside = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: outside) }
        let outsideFile = outside.appendingPathComponent("outside.txt")
        let link = root.appendingPathComponent("link.txt")
        try Data("outside".utf8).write(to: outsideFile)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsideFile)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: link, destination: root.appendingPathComponent("moved.txt"), root: root)
        }
        #expect(try Data(contentsOf: outsideFile) == Data("outside".utf8))
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("mc-vector-files-undo-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory.resolvingSymlinksInPath().standardizedFileURL
    }

}

private enum TestFailure: Error {
    case missingTrashEntry
}

@MainActor
private final class TestTrashState {
    var location: URL?

    init(_ location: URL) {
        self.location = location
    }
}
