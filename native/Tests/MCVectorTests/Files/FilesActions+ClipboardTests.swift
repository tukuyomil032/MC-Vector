// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

// Clipboard integration cases need one serialized suite because NSPasteboard is process-global.
// swiftlint:disable type_body_length
@Suite("Files actions clipboard", .serialized)
@MainActor
struct FilesActionsClipboardTests {
    @Test func keepsAnAvailableNameUnchanged() {
        #expect(FilesModel.pasteName(for: "server.properties", existing: [], suffix: "copy") == "server.properties")
    }

    @Test func addsCopyBeforeAnExtension() {
        #expect(
            FilesModel.pasteName(
                for: "server.properties", existing: ["server.properties"], suffix: "copy"
            ) == "server copy.properties"
        )
    }

    @Test func numbersRepeatedExtensionCollisions() {
        #expect(
            FilesModel.pasteName(
                for: "server.properties",
                existing: ["server.properties", "server copy.properties"],
                suffix: "copy"
            ) == "server copy 2.properties"
        )
    }

    @Test func addsCopyToNamesWithoutExtensions() {
        #expect(FilesModel.pasteName(for: "README", existing: ["README"], suffix: "copy") == "README copy")
    }

    @Test func treatsSingleDotfilesAsNamesWithoutExtensions() {
        #expect(FilesModel.pasteName(for: ".env", existing: [".env"], suffix: "copy") == ".env copy")
        #expect(FilesModel.pasteName(for: ".gitignore", existing: [".gitignore"], suffix: "copy") == ".gitignore copy")
    }

    @Test func keepsTheLeadingDotForMultiPartDotfiles() {
        #expect(
            FilesModel.pasteName(for: ".config.json", existing: [".config.json"], suffix: "copy")
                == ".config copy.json"
        )
    }

    @Test func skipsEveryOccupiedCopyCandidate() {
        #expect(
            FilesModel.pasteName(
                for: "notes.txt",
                existing: ["notes.txt", "notes copy.txt", "notes copy 2.txt"],
                suffix: "copy"
            ) == "notes copy 3.txt"
        )
    }

    @Test func usesTheLocalizedSuffixVerbatim() {
        #expect(
            FilesModel.pasteName(for: "world.zip", existing: ["world.zip"], suffix: "コピー")
                == "world コピー.zip"
        )
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func canPasteRecognizesFileURLsButNotPlainText() async throws {
        let (model, _, _, workspace) = try await openWorkspace("can-paste")
        let file = try TestDirectory.write("item", to: "item.txt", in: workspace)

        await withPasteboard(nil) {
            NSPasteboard.general.setString("plain text", forType: .string)
            #expect(!model.canPaste)

            NSPasteboard.general.clearContents()
            #expect(NSPasteboard.general.writeObjects([file as NSURL]))
            #expect(model.canPaste)
        }
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyItemsWritesSortedFileURLsAndText() async throws {
        let (model, _, _, workspace) = try await openWorkspace("copy-items")
        let first = try TestDirectory.write("first", to: "a.txt", in: workspace)
        _ = try TestDirectory.write("second", to: "b.txt", in: workspace)

        await withPasteboard(nil) {
            model.copyItems(["b.txt", "a.txt"])

            #expect(NSPasteboard.general.string(forType: .string) == "a.txt\nb.txt")
            let urls =
                NSPasteboard.general.readObjects(
                    forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [NSURL] ?? []
            #expect(
                urls.map { ($0 as URL).standardizedFileURL.path } == [
                    first.standardizedFileURL.path,
                    workspace.appendingPathComponent("b.txt").standardizedFileURL.path,
                ])
        }
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyItemsEmptyInputLeavesThePasteboardAlone() async throws {
        let (model, _, _, _) = try await openWorkspace("copy-empty")

        await withPasteboard(nil) {
            NSPasteboard.general.setString("preserve", forType: .string)
            let changeCount = NSPasteboard.general.changeCount
            model.copyItems([])
            #expect(NSPasteboard.general.changeCount == changeCount)
            #expect(NSPasteboard.general.string(forType: .string) == "preserve")
        }
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyItemsInvalidPathShowsAnErrorBeforeChangingThePasteboard() async throws {
        let (model, feedback, _, _) = try await openWorkspace("copy-invalid")

        await withPasteboard(nil) {
            NSPasteboard.general.setString("preserve", forType: .string)
            let changeCount = NSPasteboard.general.changeCount
            model.copyItems(["../outside.txt"])
            #expect(NSPasteboard.general.changeCount == changeCount)
        }

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == (L10n.optional("native.files.copyItems") ?? "Copy Items"))
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyPasteCopiesAnExternalFileDeduplicatesURLsAndFinishes() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("paste-copy")
        let sources = try TestDirectory.make("files-clipboard-source")
        let source = try TestDirectory.write("external", to: "note.txt", in: sources)

        await withPasteboard([source, source]) {
            await model.paste(move: false)
        }

        let copied = workspace.appendingPathComponent("note.txt")
        #expect(try String(contentsOf: copied, encoding: .utf8) == "external")
        #expect(model.selection == ["note.txt"])
        #expect(model.activity?.state == .done)
        #expect(!model.isBusy)
        #expect(feedback.modal == nil)
        let children = try FileManager.default.contentsOfDirectory(atPath: workspace.path)
        #expect(!children.contains { $0.hasPrefix(".mcvector-paste-") })
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyPasteUsesAUniqueNameWhenTheDestinationAlreadyHasThatName() async throws {
        let (model, _, _, workspace) = try await openWorkspace("paste-collision")
        try TestDirectory.write("existing", to: "note.txt", in: workspace)
        let sources = try TestDirectory.make("files-clipboard-collision-source")
        let source = try TestDirectory.write("incoming", to: "note.txt", in: sources)
        await model.reload()
        let copiedName = FilesModel.pasteName(
            for: "note.txt", existing: ["note.txt"], suffix: L10n.optional("native.files.copySuffix") ?? "copy")

        await withPasteboard([source]) {
            await model.paste(move: false)
        }

        #expect(model.selection == [copiedName])
        #expect(try String(contentsOf: workspace.appendingPathComponent("note.txt"), encoding: .utf8) == "existing")
        #expect(try String(contentsOf: workspace.appendingPathComponent(copiedName), encoding: .utf8) == "incoming")
        #expect(model.activity?.state == .done)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyPasteCopiesAnInternalEntryWithoutReplacingACollision() async throws {
        let (model, _, path, workspace) = try await openWorkspace("paste-internal-copy")
        let source = try TestDirectory.write("source", to: "source/item.txt", in: workspace)
        try TestDirectory.write("existing", to: "item.txt", in: workspace)
        await model.reload()
        let copiedName = FilesModel.pasteName(
            for: "item.txt", existing: ["item.txt"], suffix: L10n.optional("native.files.copySuffix") ?? "copy")

        await withPasteboard([source]) {
            await model.paste(move: false)
        }

        #expect(try String(contentsOf: source, encoding: .utf8) == "source")
        #expect(try String(contentsOf: workspace.appendingPathComponent("item.txt"), encoding: .utf8) == "existing")
        #expect(
            try String(contentsOf: workspace.appendingPathComponent(copiedName), encoding: .utf8) == "source")
        #expect(model.selection == [copiedName])
        #expect(model.path == path)
        #expect(model.activity?.state == .done)
        #expect(model.undoManager.canUndo)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func pasteMoveMovesAnInternalEntryAndUndoRedoRestoreIt() async throws {
        let (model, _, path, workspace) = try await openWorkspace("paste-move")
        try TestDirectory.write("move payload", to: "source/item.txt", in: workspace)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: true)
        let source = workspace.appendingPathComponent("source/item.txt")
        let destination = workspace.appendingPathComponent("destination/item.txt")
        model.navigate(to: path + ["destination"])
        await model.reload()

        await withPasteboard([source]) {
            await model.paste(move: true)
        }

        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move payload")
        #expect(model.selection == ["item.txt"])
        #expect(model.undoManager.canUndo)
        model.undoManager.undo()
        #expect(try String(contentsOf: source, encoding: .utf8) == "move payload")
        model.undoManager.redo()
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move payload")
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func pasteMoveResolvesACollisionAndUndoRedoRestoreTheOriginalPath() async throws {
        let (model, _, path, workspace) = try await openWorkspace("paste-move-collision")
        let source = try TestDirectory.write("move payload", to: "source/item.txt", in: workspace)
        try TestDirectory.write("existing payload", to: "destination/item.txt", in: workspace)
        let destination = workspace.appendingPathComponent(
            "destination/\(FilesModel.pasteName(for: "item.txt", existing: ["item.txt"], suffix: "copy"))")
        model.navigate(to: path + ["destination"])
        await model.reload()

        await withPasteboard([source]) {
            await model.paste(move: true)
        }

        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move payload")
        #expect(
            try String(contentsOf: workspace.appendingPathComponent("destination/item.txt"), encoding: .utf8)
                == "existing payload")
        #expect(model.selection == [destination.lastPathComponent])
        #expect(model.undoManager.canUndo)

        model.undoManager.undo()
        #expect(try String(contentsOf: source, encoding: .utf8) == "move payload")
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        model.undoManager.redo()
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move payload")
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func sameFolderMoveKeepsTheItemSelectedWithoutAnUndoEntry() async throws {
        let (model, _, _, workspace) = try await openWorkspace("paste-same-folder")
        let source = try TestDirectory.write("stay", to: "same.txt", in: workspace)
        await model.reload()

        await withPasteboard([source]) {
            await model.paste(move: true)
        }

        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(model.selection == ["same.txt"])
        #expect(model.activity == nil)
        #expect(!model.undoManager.canUndo)
    }

    @Test(
        .enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."),
        arguments: [false, true])
    func pasteRefusesToPutAFolderIntoItsOwnDescendant(move: Bool) async throws {
        let (model, feedback, path, workspace) = try await openWorkspace("paste-descendant")
        try TestDirectory.write("keep", to: "parent/child/inside.txt", in: workspace)
        let parent = workspace.appendingPathComponent("parent", isDirectory: true)
        model.navigate(to: path + ["parent", "child"])
        await model.reload()

        await withPasteboard([parent]) {
            await model.paste(move: move)
        }

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == (L10n.optional("native.files.paste") ?? "Paste"))
        #expect(try String(contentsOf: parent.appendingPathComponent("child/inside.txt"), encoding: .utf8) == "keep")
        #expect(model.activity == nil)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func movingAnExternalURLCopiesItAndUsesACollisionFreeName() async throws {
        let (model, _, _, workspace) = try await openWorkspace("paste-external-move")
        try TestDirectory.write("existing", to: "note.txt", in: workspace)
        let sources = try TestDirectory.make("files-clipboard-external-move")
        let source = try TestDirectory.write("incoming", to: "note.txt", in: sources)
        await model.reload()
        let copiedName = FilesModel.pasteName(
            for: "note.txt", existing: ["note.txt"], suffix: L10n.optional("native.files.copySuffix") ?? "copy")

        await withPasteboard([source]) {
            await model.paste(move: true)
        }

        #expect(try String(contentsOf: source, encoding: .utf8) == "incoming")
        #expect(try String(contentsOf: workspace.appendingPathComponent("note.txt"), encoding: .utf8) == "existing")
        #expect(try String(contentsOf: workspace.appendingPathComponent(copiedName), encoding: .utf8) == "incoming")
        #expect(model.selection == [copiedName])
        #expect(model.activity?.state == .done)
        #expect(model.undoManager.canUndo)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func movePasteMovesInternalSourcesAndCopiesExternalSources() async throws {
        let (model, feedback, path, workspace) = try await openWorkspace("paste-move-mixed")
        let internalSource = try TestDirectory.write("internal", to: "source/internal.txt", in: workspace)
        let externalDirectory = try TestDirectory.make("files-clipboard-mixed-source")
        let externalSource = try TestDirectory.write("external", to: "outside.txt", in: externalDirectory)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: false)
        model.navigate(to: path + ["destination"])
        await model.reload()

        await withPasteboard([internalSource, externalSource]) {
            await model.paste(move: true)
        }

        let destination = workspace.appendingPathComponent("destination", isDirectory: true)
        #expect(!FileManager.default.fileExists(atPath: internalSource.path))
        #expect(
            try String(contentsOf: destination.appendingPathComponent("internal.txt"), encoding: .utf8) == "internal")
        #expect(
            try String(contentsOf: destination.appendingPathComponent("outside.txt"), encoding: .utf8) == "external")
        #expect(try String(contentsOf: externalSource, encoding: .utf8) == "external")
        #expect(model.selection == ["internal.txt", "outside.txt"])
        #expect(model.activity?.state == .done)
        #expect(model.undoManager.canUndo)
        #expect(feedback.modal == nil)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func movePasteOfAMissingInternalEntryShowsAMoveErrorAndClearsActivity() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("paste-move-missing")
        // From another folder: one already in this folder only stays selected.
        let other = workspace.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let missing = other.appendingPathComponent("missing.txt")

        await withPasteboard([missing]) {
            await model.paste(move: true)
        }

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.moveFailed"))
        #expect(model.activity == nil)
        #expect(!model.isBusy)
        #expect(!model.undoManager.canUndo)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func pasteKeepsSuccessfulCopiesAndReportsTheFirstFailure() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("paste-partial")
        let sources = try TestDirectory.make("files-clipboard-partial-source")
        let valid = try TestDirectory.write("copied", to: "valid.txt", in: sources)
        let missing = sources.appendingPathComponent("missing.txt")

        await withPasteboard([valid, missing]) {
            await model.paste(move: false)
        }

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.uploadFailed"))
        #expect(try String(contentsOf: workspace.appendingPathComponent("valid.txt"), encoding: .utf8) == "copied")
        #expect(model.selection == ["valid.txt"])
        #expect(model.activity?.state == .done)
        #expect(model.undoManager.canUndo)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: workspace.path).allSatisfy {
                !$0.hasPrefix(".mcvector-paste-")
            })
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func pasteFailureBeforeStagingClearsActivityAndShowsAnError() async throws {
        let (model, feedback, _, _) = try await openWorkspace("paste-list-failure")
        model.navigate(to: ["missing-destination-\(UUID().uuidString)"])
        let sources = try TestDirectory.make("files-clipboard-list-source")
        let source = try TestDirectory.write("payload", to: "item.txt", in: sources)

        await withPasteboard([source]) {
            await model.paste(move: false)
        }

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.uploadFailed"))
        #expect(model.activity == nil)
        #expect(!model.isBusy)
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func pasteIgnoresEmptyPasteboardsAndBusyModels() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("paste-guard")
        let source = try TestDirectory.write("do not copy", to: "source.txt", in: workspace)

        await withPasteboard(nil) {
            #expect(!model.canPaste)
            await model.paste(move: false)
            #expect(model.activity == nil)

            #expect(NSPasteboard.general.writeObjects([source as NSURL]))
            model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
            await model.paste(move: false)
            #expect(model.activity?.message == "busy")
        }

        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("source copy.txt").path))
        #expect(feedback.modal == nil)
    }

    @Test func newFolderWithSelectionMovesItemsAndItsUndoRedoAreSafe() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("new-folder-selection")
        try TestDirectory.write("one", to: "one.txt", in: workspace)
        try TestDirectory.write("two", to: "two.txt", in: workspace)
        await model.reload()
        let folderName = L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items"
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent(folderName), withIntermediateDirectories: false)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("\(folderName) 2"), withIntermediateDirectories: false)

        let action = Task { await model.newFolderWithSelection(["one.txt", "two.txt"]) }
        let prompt = await FeedbackDriver.prompt(feedback, cancel: true)
        #expect(prompt?.defaultValue == "\(folderName) 3")
        #expect(prompt?.selectsBaseName == true)
        await action.value

        let folder = workspace.appendingPathComponent("\(folderName) 3", isDirectory: true)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("one.txt").path))
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("two.txt").path))
        #expect(model.selection == ["\(folderName) 3"])
        #expect(model.undoManager.canUndo)

        model.undoManager.undo()
        #expect(try String(contentsOf: workspace.appendingPathComponent("one.txt"), encoding: .utf8) == "one")
        #expect(try String(contentsOf: workspace.appendingPathComponent("two.txt"), encoding: .utf8) == "two")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        model.undoManager.redo()
        #expect(try String(contentsOf: folder.appendingPathComponent("one.txt"), encoding: .utf8) == "one")
        #expect(try String(contentsOf: folder.appendingPathComponent("two.txt"), encoding: .utf8) == "two")
    }

    @Test func newFolderWithSelectionReportsWhenEveryMoveFailsAndRemovesTheEmptyFolder() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("new-folder-failure")
        let folderName = L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items"

        await model.newFolderWithSelection(["missing.txt"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.moveFailed"))
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent(folderName).path))
        #expect(!model.undoManager.canUndo)
    }

    @Test func newFolderWithSelectionKeepsSuccessfulMovesWhenAnotherMoveFails() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("new-folder-partial-failure")
        let folderName = L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items"
        let source = try TestDirectory.write("keep", to: "one.txt", in: workspace)
        await model.reload()
        let action = Task { await model.newFolderWithSelection(["one.txt", "missing.txt"]) }

        let prompt = await FeedbackDriver.prompt(feedback, cancel: true)
        #expect(prompt?.defaultValue == folderName)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        let folder = workspace.appendingPathComponent(folderName, isDirectory: true)
        #expect(error?.title == L10n.t("files.toast.moveFailed"))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: folder.appendingPathComponent("one.txt"), encoding: .utf8) == "keep")
        #expect(model.selection == [folderName])
        #expect(model.undoManager.canUndo)

        model.undoManager.undo()
        #expect(try String(contentsOf: source, encoding: .utf8) == "keep")
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func newFolderWithSelectionIgnoresEmptyAndBusyRequests() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("new-folder-guard")
        let source = try TestDirectory.write("stay", to: "one.txt", in: workspace)
        let folderName = L10n.optional("native.files.newFolderWithItems") ?? "New Folder with Items"
        await model.reload()

        await model.newFolderWithSelection([])
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent(folderName).path))
        model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
        await model.newFolderWithSelection(["one.txt"])

        #expect(model.activity?.message == "busy")
        #expect(FileManager.default.fileExists(atPath: source.path))
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent(folderName).path))
        #expect(feedback.modal == nil)
    }

    // swiftlint:disable:next large_tuple
    private func openWorkspace(_ name: String) async throws -> (
        model: FilesModel, feedback: FeedbackCenter, path: [String], url: URL
    ) {
        let workspace = try TestCore.workspace(name)
        let model = FilesModel(serverID: TestCore.serverID)
        let feedback = FeedbackCenter()
        model.feedback = feedback
        model.navigate(to: [workspace.relative])
        await model.reload()
        return (model, feedback, [workspace.relative], workspace.url)
    }

    private struct PasteboardRepresentation {
        let type: NSPasteboard.PasteboardType
        let data: Data
    }

    private func withPasteboard(_ urls: [URL]?, operation: () async -> Void) async {
        let pasteboard = NSPasteboard.general
        var couldRestoreEverything = true
        let previousItems = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type -> PasteboardRepresentation? in
                guard let data = item.data(forType: type) else {
                    couldRestoreEverything = false
                    return nil
                }
                return PasteboardRepresentation(type: type, data: data)
            }
        }
        guard couldRestoreEverything else {
            #expect(Bool(false), "The existing pasteboard has promised content that this test cannot restore.")
            return
        }

        defer {
            pasteboard.clearContents()
            let restored = previousItems.map { representations in
                let item = NSPasteboardItem()
                for representation in representations {
                    item.setData(representation.data, forType: representation.type)
                }
                return item
            }
            if !restored.isEmpty { _ = pasteboard.writeObjects(restored) }
        }

        pasteboard.clearContents()
        if let urls { #expect(pasteboard.writeObjects(urls.map { $0 as NSURL })) }
        await operation()
    }
}
// swiftlint:enable type_body_length
