// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

// swiftlint:disable type_body_length
@Suite("Files actions undo")
struct FilesActionsUndoTests {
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

    @Test @MainActor func failedUndoShowsAnErrorAndDoesNotRegisterARedo() async {
        enum ExpectedFailure: Error { case missing }
        let model = FilesModel(serverID: "undo-failure-\(UUID().uuidString)")
        let feedback = FeedbackCenter()
        model.feedback = feedback

        model.recordFileUndo(actionName: "Move", undo: { throw ExpectedFailure.missing }, redo: {})
        model.undoManager.undo()

        #expect(!model.undoManager.canRedo)
        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("native.files.undoFailed"))
    }

    @Test func restoreTrashItemReturnsTheCapturedEntryWithoutOverwriting() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let simulatedTrash = try TestDirectory.make("files-undo-trash")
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
        let simulatedTrash = try TestDirectory.make("files-undo-trash")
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

    @Test func moveEntryRejectsDescendantsInvalidRootsAndUnsafeParents() throws {
        let root = try temporaryDirectory()
        let outside = try TestDirectory.make("files-undo-outside")
        defer { try? FileManager.default.removeItem(at: outside) }
        let sourceDirectory = root.appendingPathComponent("source", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: false)
        let sourceFile = try TestDirectory.write("source", to: "source.txt", in: root)
        let parentFile = try TestDirectory.write("not a directory", to: "parent", in: root)
        let symlinkTarget = try TestDirectory.write("outside", to: "target.txt", in: outside)
        let symlink = root.appendingPathComponent("linked.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: symlinkTarget)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: sourceDirectory,
                destination: sourceDirectory.appendingPathComponent("child.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: root, destination: outside.appendingPathComponent("root"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: sourceFile,
                destination: root.appendingPathComponent("missing-parent/new.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: sourceFile,
                destination: parentFile.appendingPathComponent("child.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntry(
                source: symlink, destination: root.appendingPathComponent("moved-link.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.createDirectory(at: sourceFile, root: URL(string: "https://example.invalid/root")!)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.createDirectory(
                at: outside.appendingPathComponent("new"), root: outside.appendingPathComponent("missing"))
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.createDirectory(at: sourceFile, root: sourceFile)
        }

        #expect(try Data(contentsOf: sourceFile) == Data("source".utf8))
        #expect(try Data(contentsOf: symlinkTarget) == Data("outside".utf8))
    }

    @Test func moveEntriesRollsBackCompletedMovesWhenALaterParentDisappears() throws {
        let root = try temporaryDirectory()
        let directory = root.appendingPathComponent("directory", isDirectory: true)
        let movedDirectory = root.appendingPathComponent("moved-directory", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let firstEntry = try TestDirectory.write("first", to: "directory/first.txt", in: root)
        let secondEntry = try TestDirectory.write("second", to: "second.txt", in: root)
        let unreachableDestination = directory.appendingPathComponent("late.txt")

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.moveEntries(
                [
                    (source: directory, destination: movedDirectory),
                    (source: secondEntry, destination: unreachableDestination),
                ],
                root: root)
        }

        #expect(FileManager.default.fileExists(atPath: directory.path))
        #expect(!FileManager.default.fileExists(atPath: movedDirectory.path))
        #expect(try Data(contentsOf: firstEntry) == Data("first".utf8))
        #expect(try Data(contentsOf: secondEntry) == Data("second".utf8))
        #expect(!FileManager.default.fileExists(atPath: unreachableDestination.path))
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

    @Test func movingAnEntryToItsCurrentPathIsAFilePreservingNoOp() throws {
        let root = try temporaryDirectory()
        let entry = try TestDirectory.write("contents", to: "same.txt", in: root)

        try FilesUndoOperations.moveEntry(source: entry, destination: entry, root: root)

        #expect(try Data(contentsOf: entry) == Data("contents".utf8))
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["same.txt"])
    }

    @Test func createAndRemoveManagedDirectoriesAndFiles() throws {
        let root = try temporaryDirectory()
        let folder = root.appendingPathComponent("new", isDirectory: true)
        let file = root.appendingPathComponent("file.txt")

        try FilesUndoOperations.createDirectory(at: folder, root: root)
        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(throws: (any Error).self) { try FilesUndoOperations.createDirectory(at: folder, root: root) }
        try TestDirectory.write("remove", to: "file.txt", in: root)
        #expect(throws: (any Error).self) { try FilesUndoOperations.removeEmptyDirectory(at: file, root: root) }

        try FilesUndoOperations.removeCreatedEntry(at: file, root: root)
        try FilesUndoOperations.removeEmptyDirectory(at: folder, root: root)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func externalCopyStaysInsideTheManagedWorkspace() throws {
        let root = try temporaryDirectory()
        let external = try TestDirectory.make("files-undo-external")
        let source = try TestDirectory.write("external bytes", to: "outside.txt", in: external)
        let destination = root.appendingPathComponent("imported.txt")

        try FilesUndoOperations.copyExternalEntry(source: source, destination: destination, root: root)

        #expect(try String(contentsOf: destination, encoding: .utf8) == "external bytes")
        #expect(try String(contentsOf: source, encoding: .utf8) == "external bytes")
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyExternalEntry(
                source: URL(string: "https://example.invalid/file.txt")!,
                destination: root.appendingPathComponent("remote.txt"), root: root)
        }
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("remote.txt").path))
    }

    @Test func copyCreateAndRemoveOperationsRejectInvalidPathsWithoutChangingFiles() throws {
        let root = try temporaryDirectory()
        let outside = try TestDirectory.make("files-undo-copy-guards")
        defer { try? FileManager.default.removeItem(at: outside) }
        let source = try TestDirectory.write("source", to: "source.txt", in: root)
        let outsideSource = try TestDirectory.write("external", to: "outside.txt", in: outside)
        let destination = try TestDirectory.write("keep", to: "destination.txt", in: root)
        let symlink = root.appendingPathComponent("symlink.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outsideSource)
        let nonEmptyDirectory = root.appendingPathComponent("non-empty", isDirectory: true)
        try FileManager.default.createDirectory(at: nonEmptyDirectory, withIntermediateDirectories: false)
        let child = try TestDirectory.write("keep child", to: "non-empty/child.txt", in: root)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyEntry(source: source, destination: destination, root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyEntry(
                source: source, destination: source.appendingPathComponent("child.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyEntry(
                source: symlink, destination: root.appendingPathComponent("copy.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyEntry(
                source: root.appendingPathComponent("missing.txt"),
                destination: root.appendingPathComponent("copy.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyExternalEntry(
                source: symlink, destination: root.appendingPathComponent("external-copy.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.copyExternalEntry(
                source: outsideSource, destination: destination, root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.createDirectory(at: root.appendingPathComponent("new/child"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.removeCreatedEntry(at: root.appendingPathComponent("missing.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.removeEmptyDirectory(at: nonEmptyDirectory, root: root)
        }

        #expect(try Data(contentsOf: source) == Data("source".utf8))
        #expect(try Data(contentsOf: destination) == Data("keep".utf8))
        #expect(try Data(contentsOf: child) == Data("keep child".utf8))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("external-copy.txt").path))
    }

    @Test func trashEntryRejectsMissingAndSymbolicLinkEntriesBeforeTrashAccess() throws {
        let root = try temporaryDirectory()
        let outside = try TestDirectory.make("files-undo-trash-guard")
        defer { try? FileManager.default.removeItem(at: outside) }
        let outsideFile = try TestDirectory.write("keep", to: "outside.txt", in: outside)
        let link = root.appendingPathComponent("linked.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outsideFile)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.trashEntry(at: root.appendingPathComponent("missing.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.trashEntry(at: link, root: root)
        }
        #expect(try Data(contentsOf: outsideFile) == Data("keep".utf8))
    }

    @Test func restoringTrashRejectsManagedTrashPathsAndOverwrites() throws {
        let root = try temporaryDirectory()
        let insideTrash = try TestDirectory.write("managed", to: "inside-trash.txt", in: root)
        let externalTrash = try TestDirectory.make("files-undo-restore")
        let trashed = try TestDirectory.write("trashed", to: "sample.txt", in: externalTrash)
        let destination = try TestDirectory.write("keep", to: "sample.txt", in: root)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(
                from: insideTrash, to: root.appendingPathComponent("restored.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(from: trashed, to: destination, root: root)
        }

        #expect(try String(contentsOf: insideTrash, encoding: .utf8) == "managed")
        #expect(try String(contentsOf: trashed, encoding: .utf8) == "trashed")
        #expect(try String(contentsOf: destination, encoding: .utf8) == "keep")
    }

    @Test func restoreTrashItemRejectsMissingSymlinkAndUnsafeDestinations() throws {
        let root = try temporaryDirectory()
        let trash = try TestDirectory.make("files-undo-restore-guards")
        defer { try? FileManager.default.removeItem(at: trash) }
        let trashed = try TestDirectory.write("restore", to: "restore.txt", in: trash)
        let outsideDestination = trash.appendingPathComponent("outside-destination.txt")
        let missingTrash = trash.appendingPathComponent("missing.txt")
        let outsideFile = try TestDirectory.write("outside", to: "outside.txt", in: trash)
        let symlink = trash.appendingPathComponent("symlink.txt")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outsideFile)

        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(
                from: URL(string: "https://example.invalid/trash")!,
                to: root.appendingPathComponent("restored.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(
                from: missingTrash, to: root.appendingPathComponent("restored.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(
                from: symlink, to: root.appendingPathComponent("restored.txt"), root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(from: trashed, to: outsideDestination, root: root)
        }
        #expect(throws: (any Error).self) {
            try FilesUndoOperations.restoreTrashItem(
                from: trashed, to: root.appendingPathComponent("missing-parent/restored.txt"), root: root)
        }

        #expect(try Data(contentsOf: trashed) == Data("restore".utf8))
        #expect(try Data(contentsOf: outsideFile) == Data("outside".utf8))
    }

    private func temporaryDirectory() throws -> URL {
        try TestCore.workspace("files-undo").url
    }

}
// swiftlint:enable type_body_length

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
