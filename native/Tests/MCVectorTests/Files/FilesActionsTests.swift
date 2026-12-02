// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

// This suite intentionally covers the full action surface in one focused test type.
// swiftlint:disable type_body_length
@Suite("Files actions", .serialized)
@MainActor
struct FilesActionsTests {
    @Test(arguments: [false, true])
    func createWritesAnEntryAndSelectsIt(isDirectory: Bool) async throws {
        let (model, feedback, path, workspace) = try await openWorkspace("create-\(isDirectory)")
        let name = isDirectory ? "created-folder" : "created-file.txt"
        let url = workspace.appendingPathComponent(name, isDirectory: isDirectory)

        let action = Task { await model.create(isDirectory: isDirectory) }
        let prompt = await FeedbackDriver.prompt(feedback, with: "  \(name)  ")
        #expect(prompt?.title == L10n.t(isDirectory ? "native.files.newFolder" : "native.files.newFile"))
        #expect(
            prompt?.placeholder
                == L10n.t(
                    isDirectory ? "files.modal.newFolderPlaceholder" : "files.modal.newFilePlaceholder"))
        await action.value

        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(model.selection == [name])
        #expect(model.undoManager.canUndo)
        #expect(model.path == path)
    }

    @Test func createCancellationLeavesTheWorkspaceUntouched() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("create-cancel")
        let action = Task { await model.create(isDirectory: false) }

        let prompt = await FeedbackDriver.prompt(feedback, cancel: true)
        #expect(prompt != nil)
        await action.value

        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.path).isEmpty)
        #expect(!model.undoManager.canUndo)
        #expect(feedback.modal == nil)
    }

    @Test func createRejectsANameWithAPathSeparatorAndShowsAnError() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("create-invalid")
        let action = Task { await model.create(isDirectory: false) }

        #expect(await FeedbackDriver.prompt(feedback, with: "nested/file.txt") != nil)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.createFailed"))
        #expect(try FileManager.default.contentsOfDirectory(atPath: workspace.path).isEmpty)
        #expect(!model.undoManager.canUndo)
    }

    @Test func createDoesNotReplaceAnExistingEntry() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("create-collision")
        let existing = try TestDirectory.write("keep", to: "occupied.txt", in: workspace)
        let action = Task { await model.create(isDirectory: false) }

        #expect(await FeedbackDriver.prompt(feedback, with: "occupied.txt") != nil)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.createFailed"))
        #expect(try String(contentsOf: existing, encoding: .utf8) == "keep")
        #expect(!model.undoManager.canUndo)
    }

    @Test func renameUsesThePromptSelectionAndSupportsUndoAndRedo() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("rename")
        try TestDirectory.write("contents", to: "before.txt", in: workspace)
        await model.reload()
        let action = Task { await model.rename("before.txt") }

        let prompt = await FeedbackDriver.prompt(feedback, with: "  after.txt  ")
        #expect(prompt?.defaultValue == "before.txt")
        #expect(prompt?.selectsBaseName == true)
        await action.value

        let before = workspace.appendingPathComponent("before.txt")
        let after = workspace.appendingPathComponent("after.txt")
        #expect(!FileManager.default.fileExists(atPath: before.path))
        #expect(try String(contentsOf: after, encoding: .utf8) == "contents")
        #expect(model.selection == ["after.txt"])
        #expect(model.undoManager.canUndo)

        model.undoManager.undo()
        #expect(try String(contentsOf: before, encoding: .utf8) == "contents")
        model.undoManager.redo()
        #expect(try String(contentsOf: after, encoding: .utf8) == "contents")
    }

    @Test func renameCancellationBlankAndSameNameAreNoOps() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("rename-noop")
        try TestDirectory.write("contents", to: "stable.txt", in: workspace)
        await model.reload()

        let cancelled = Task { await model.rename("stable.txt") }
        #expect(await FeedbackDriver.prompt(feedback, cancel: true) != nil)
        await cancelled.value

        let blank = Task { await model.rename("stable.txt") }
        #expect(await FeedbackDriver.prompt(feedback, with: "   ") != nil)
        await blank.value

        let same = Task { await model.rename("stable.txt") }
        #expect(await FeedbackDriver.prompt(feedback, with: "stable.txt") != nil)
        await same.value

        #expect(try String(contentsOf: workspace.appendingPathComponent("stable.txt"), encoding: .utf8) == "contents")
        #expect(!model.undoManager.canUndo)
        #expect(feedback.modal == nil)
    }

    @Test func renameOfAMissingEntryShowsAnErrorWithoutRegisteringUndo() async throws {
        let (model, feedback, _, _) = try await openWorkspace("rename-missing")
        let action = Task { await model.rename("missing.txt") }

        #expect(await FeedbackDriver.prompt(feedback, with: "renamed.txt") != nil)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.renameFailed"))
        #expect(!model.undoManager.canUndo)
    }

    @Test func renameDoesNotReplaceAnExistingEntry() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("rename-collision")
        let source = try TestDirectory.write("source", to: "source.txt", in: workspace)
        let destination = try TestDirectory.write("keep", to: "occupied.txt", in: workspace)
        await model.reload()
        let action = Task { await model.rename("source.txt") }

        #expect(await FeedbackDriver.prompt(feedback, with: "occupied.txt") != nil)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.renameFailed"))
        #expect(try String(contentsOf: source, encoding: .utf8) == "source")
        #expect(try String(contentsOf: destination, encoding: .utf8) == "keep")
        #expect(!model.undoManager.canUndo)
    }

    @Test func duplicateCopiesFilesAndFoldersSelectsThemAndFinishesActivity() async throws {
        let (model, _, _, workspace) = try await openWorkspace("duplicate")
        try TestDirectory.write("file bytes", to: "source.txt", in: workspace)
        try TestDirectory.write("folder bytes", to: "folder/inside.txt", in: workspace)
        await model.reload()

        await model.duplicate(["source.txt", "folder"])

        let copies = try await CoreClient.listFiles(serverID: TestCore.serverID, relative: model.currentPath)
        #expect(model.selection.count == 2)
        #expect(model.selection.isSubset(of: Set(copies.map(\.name))))
        #expect(model.activity?.state == .done)
        #expect(!model.isBusy)
        let copiedFile = model.selection.first { $0.hasSuffix(".txt") }
        let copiedFolder = model.selection.first { $0 != copiedFile }
        #expect(copiedFile != nil)
        #expect(copiedFolder != nil)
        if let copiedFile {
            #expect(
                try String(contentsOf: workspace.appendingPathComponent(copiedFile), encoding: .utf8) == "file bytes")
            #expect(model.activity?.anchor != .folder)
        }
        if let copiedFolder {
            #expect(
                try String(
                    contentsOf: workspace.appendingPathComponent(copiedFolder).appendingPathComponent("inside.txt"),
                    encoding: .utf8
                ) == "folder bytes")
        }
    }

    @Test func duplicateMissingNamesReportsAnErrorAndClearsActivity() async throws {
        let (model, feedback, _, _) = try await openWorkspace("duplicate-missing")

        await model.duplicate(["missing.txt"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("native.files.duplicateFailed"))
        #expect(model.activity == nil)
        #expect(!model.undoManager.canUndo)
    }

    @Test func duplicateIgnoresEmptyInputAndBusyModels() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("duplicate-guard")
        try TestDirectory.write("source", to: "source.txt", in: workspace)
        await model.reload()

        await model.duplicate([])
        #expect(model.activity == nil)
        model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
        await model.duplicate(["source.txt"])

        #expect(model.activity?.message == "busy")
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("source copy.txt").path))
        #expect(feedback.modal == nil)
    }

    @Test func moveRequestsSortSelectedPathsAndFollowTheCurrentFolder() async throws {
        let (model, _, path, workspace) = try await openWorkspace("move-request")
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("child"), withIntermediateDirectories: true)

        model.requestMove([])
        #expect(model.moveRequest == nil)

        model.requestMove(["z.txt", "a.txt"])
        #expect(
            model.moveRequest?.entries == [
                (path + ["a.txt"]).joined(separator: "/"), (path + ["z.txt"]).joined(separator: "/"),
            ])
        #expect(model.moveRequest?.start == path)

        model.navigate(to: path + ["child"])
        model.requestMoveCurrentFolder()
        #expect(model.moveRequest?.entries == [(path + ["child"]).joined(separator: "/")])
        #expect(model.moveRequest?.start == path)

        let previous = model.moveRequest
        model.navigate(to: [])
        model.requestMoveCurrentFolder()
        #expect(model.moveRequest?.id == previous?.id)
    }

    @Test func moveMovesAnEntryAndUndoRedoRestoreItsLocation() async throws {
        let (model, _, path, workspace) = try await openWorkspace("move")
        try TestDirectory.write("move me", to: "source.txt", in: workspace)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: true)
        await model.reload()
        let source = workspace.appendingPathComponent("source.txt")
        let destination = workspace.appendingPathComponent("destination/source.txt")

        await model.move([(path + ["source.txt"]).joined(separator: "/")], to: path + ["destination"])

        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move me")
        #expect(model.selection.isEmpty)
        #expect(model.undoManager.canUndo)
        model.undoManager.undo()
        #expect(try String(contentsOf: source, encoding: .utf8) == "move me")
        model.undoManager.redo()
        #expect(try String(contentsOf: destination, encoding: .utf8) == "move me")
    }

    @Test func moveReportsFailureAfterKeepingEarlierMovesUndoable() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("move-partial")
        try TestDirectory.write("first", to: "first.txt", in: workspace)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: true)
        await model.reload()
        let source = workspace.appendingPathComponent("first.txt")
        let destination = workspace.appendingPathComponent("destination/first.txt")

        await model.move(
            ["first.txt", "missing.txt"].map { (model.path + [$0]).joined(separator: "/") },
            to: model.path + ["destination"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.moveFailed"))
        #expect(!FileManager.default.fileExists(atPath: source.path))
        #expect(try String(contentsOf: destination, encoding: .utf8) == "first")
        #expect(model.undoManager.canUndo)
        model.undoManager.undo()
        #expect(try String(contentsOf: source, encoding: .utf8) == "first")
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func movingTheCurrentFolderNavigatesWithIt() async throws {
        let (model, _, path, workspace) = try await openWorkspace("move-current")
        try TestDirectory.write("inside", to: "current/inside.txt", in: workspace)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: true)
        model.navigate(to: path + ["current"])
        await model.reload()

        await model.move([model.currentPath], to: path + ["destination"])

        #expect(model.path == path + ["destination", "current"])
        #expect(
            try String(contentsOf: workspace.appendingPathComponent("destination/current/inside.txt"), encoding: .utf8)
                == "inside")
    }

    @Test func moveIgnoresEmptyEntriesAndReportsAFirstEntryFailure() async throws {
        let (model, feedback, path, _) = try await openWorkspace("move-first-failure")

        await model.move([], to: path)
        #expect(!model.undoManager.canUndo)
        #expect(feedback.modal == nil)

        await model.move([(path + ["missing.txt"]).joined(separator: "/")], to: path)

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.moveFailed"))
        #expect(model.path == path)
        #expect(!model.undoManager.canUndo)
    }

    @Test func dropDoesNotMoveTheTargetOntoItself() async throws {
        let (model, _, path, workspace) = try await openWorkspace("drop")
        try TestDirectory.write("drop me", to: "source.txt", in: workspace)
        try FileManager.default.createDirectory(
            at: workspace.appendingPathComponent("destination"), withIntermediateDirectories: true)
        await model.reload()

        await model.drop(["destination"], onto: "destination")
        #expect(FileManager.default.fileExists(atPath: workspace.appendingPathComponent("destination").path))
        #expect(!model.undoManager.canUndo)

        await model.drop(["source.txt", "destination"], onto: "destination")
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("source.txt").path))
        #expect(
            try String(
                contentsOf: workspace.appendingPathComponent("destination/source.txt"), encoding: .utf8
            ) == "drop me")
        #expect(model.path == path)
    }

    @Test func trashCancellationShowsDestructiveConfirmationAndKeepsTheEntry() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("trash-cancel")
        try TestDirectory.write("keep", to: "folder/inside.txt", in: workspace)
        await model.reload()
        let folder = workspace.appendingPathComponent("folder", isDirectory: true)
        let action = Task { await model.trash(["folder"]) }

        let request = await confirmationRequest(feedback)
        #expect(request?.isDanger == true)
        #expect(request?.description == L10n.t("native.files.trashFolderNote"))
        #expect(request?.confirmLabel == L10n.t("native.files.moveToTrash"))
        feedback.finishConfirm(false)
        await action.value

        #expect(FileManager.default.fileExists(atPath: folder.path))
        #expect(try String(contentsOf: folder.appendingPathComponent("inside.txt"), encoding: .utf8) == "keep")
        #expect(model.activity == nil)
        #expect(feedback.modal == nil)
    }

    @Test func trashRejectsASymbolicLinkBeforeMovingAnything() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("trash-symlink")
        let external = try TestDirectory.make("files-trash-external")
        let outside = try TestDirectory.write("preserve", to: "outside.txt", in: external)
        let link = workspace.appendingPathComponent("link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        await model.reload()
        let action = Task { await model.trash(["link.txt"]) }

        let request = await confirmationRequest(feedback)
        #expect(request?.isDanger == true)
        feedback.finishConfirm(true)
        await action.value

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("native.files.trashFailed"))
        #expect(FileManager.default.fileExists(atPath: link.path))
        #expect(try String(contentsOf: outside, encoding: .utf8) == "preserve")
        #expect(model.activity == nil)
        #expect(!model.undoManager.canUndo)
    }

    @Test func trashListsAtMostFiveSelectedNamesAndDoesNothingWhenBusy() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("trash-many")
        let names = (1...6).map { "item-\($0).txt" }
        for name in names { try TestDirectory.write(name, to: name, in: workspace) }
        await model.reload()
        let action = Task { await model.trash(Set(names)) }

        let request = await confirmationRequest(feedback)
        #expect(request?.isDanger == true)
        #expect(request?.description?.contains("item-1.txt") == true)
        #expect(request?.description?.contains("item-5.txt") == true)
        #expect(request?.description?.contains("item-6.txt") == false)
        #expect(request?.description?.hasSuffix("\n…") == true)
        feedback.finishConfirm(false)
        await action.value

        model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
        await model.trash([names[0]])
        #expect(model.activity?.message == "busy")
        #expect(feedback.modal == nil)
        #expect(FileManager.default.fileExists(atPath: workspace.appendingPathComponent(names[0]).path))
    }

    @Test func compressCreatesAndSelectsAnArchiveWithFinishedActivity() async throws {
        let (model, _, _, workspace) = try await openWorkspace("compress")
        try TestDirectory.write("inside archive", to: "source.txt", in: workspace)
        await model.reload()

        await model.compress(["source.txt"])

        let archiveName = "source.txt.zip"
        let archive = workspace.appendingPathComponent(archiveName)
        #expect(FileManager.default.fileExists(atPath: archive.path))
        #expect(model.selection == [archiveName])
        #expect(model.activity?.state == .done)
        #expect(model.activity?.anchor == .row(archiveName))
        #expect(!model.isBusy)
    }

    @Test func compressFailureShowsAnErrorAndClearsActivity() async throws {
        let (model, feedback, _, _) = try await openWorkspace("compress-failure")

        await model.compress(["missing.txt"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.compressFailed"))
        #expect(model.activity == nil)
    }

    @Test func compressIgnoresEmptyAndBusyRequests() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("compress-guard")
        try TestDirectory.write("source", to: "source.txt", in: workspace)
        await model.reload()

        await model.compress([])
        #expect(model.activity == nil)

        model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
        await model.compress(["source.txt"])

        #expect(model.activity?.message == "busy")
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("source.zip").path))
        #expect(feedback.modal == nil)
    }

    @Test func extractCreatesAndSelectsTheArchiveFolder() async throws {
        let (model, _, _, workspace) = try await openWorkspace("extract")
        try TestDirectory.write("payload", to: "payload.txt", in: workspace)
        let archive = try await CoreClient.compressFileEntries(
            serverID: TestCore.serverID, parent: model.currentPath, names: ["payload.txt"])
        await model.reload()

        await model.extract([archive])

        #expect(model.selection.count == 1)
        #expect(
            model.selection.first.map {
                FileManager.default.fileExists(
                    atPath: workspace.appendingPathComponent($0).appendingPathComponent("payload.txt").path)
            } == true)
        #expect(model.activity?.state == .done)
        #expect(!model.isBusy)
    }

    @Test func extractFailureBeforeCreatingAnyFolderShowsAnErrorAndClearsActivity() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("extract-first-failure")
        try TestDirectory.write("not a zip", to: "invalid.zip", in: workspace)
        await model.reload()

        await model.extract(["invalid.zip"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.extractFailed"))
        #expect(model.selection.isEmpty)
        #expect(model.activity == nil)
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("invalid").path))
    }

    @Test func extractKeepsEarlierArchivesAndReportsALaterFailure() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("extract-partial")
        try TestDirectory.write("payload", to: "payload.txt", in: workspace)
        let archive = try await CoreClient.compressFileEntries(
            serverID: TestCore.serverID, parent: model.currentPath, names: ["payload.txt"])
        try TestDirectory.write("not a zip", to: "z-invalid.zip", in: workspace)
        await model.reload()

        await model.extract([archive, "z-invalid.zip"])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.extractFailed"))
        #expect(model.selection.count == 1)
        #expect(
            model.selection.first.map {
                FileManager.default.fileExists(
                    atPath: workspace.appendingPathComponent($0).appendingPathComponent("payload.txt").path)
            } == true)
        #expect(model.activity == nil)
    }

    @Test func extractIgnoresEmptyNonZipAndBusyRequests() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("extract-guard")
        try TestDirectory.write("not a zip", to: "not-a-zip.txt", in: workspace)
        await model.reload()

        await model.extract([])
        await model.extract(["not-a-zip.txt"])
        #expect(model.activity == nil)
        model.activity = FileActivity(anchor: .folder, message: "busy", state: .running)
        await model.extract(["source.zip"])
        #expect(model.activity?.message == "busy")
        #expect(feedback.modal == nil)
        #expect(!FileManager.default.fileExists(atPath: workspace.appendingPathComponent("source").path))
    }

    @Test func importCopiesAnExternalFileAndSelectsItsName() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("import")
        let sources = try TestDirectory.make("files-action-import")
        let source = try TestDirectory.write("external bytes", to: "server.properties", in: sources)

        await model.importFiles([source])

        let imported = workspace.appendingPathComponent("server.properties")
        #expect(try String(contentsOf: imported, encoding: .utf8) == "external bytes")
        #expect(model.selection == ["server.properties"])
        #expect(feedback.modal == nil)
    }

    @Test func finderPathTargetsTheCurrentFolderOrSelectedEntry() async throws {
        let (model, _, path, _) = try await openWorkspace("finder-path")

        #expect(model.finderRelativePath(nil) == path.joined(separator: "/"))
        #expect(model.finderRelativePath("config.yml") == (path + ["config.yml"]).joined(separator: "/"))
    }

    @Test(.enabled(if: TestPasteboard.isAvailable, "The runner cannot access an NSPasteboard service."))
    func copyPathsUsesCurrentFolderAndSortedSelection() async throws {
        let (model, _, path, _) = try await openWorkspace("copy-paths")

        await withActionPasteboard {
            model.copyPaths([])
            #expect(NSPasteboard.general.string(forType: .string) == path.joined(separator: "/"))
            #expect(model.activity?.state == .done)
            #expect(model.activity?.anchor == .folder)

            model.copyPaths(["z.txt", "a.txt"])
            let expectedPaths = [path + ["a.txt"], path + ["z.txt"]]
                .map { $0.joined(separator: "/") }.joined(separator: "\n")
            #expect(NSPasteboard.general.string(forType: .string) == expectedPaths)
            #expect(model.activity?.message == L10n.t("native.files.activity.pathCopied"))
            #expect(model.activity?.anchor == .folder)

            model.copyPaths(["z.txt"])
            #expect(model.activity?.anchor == .row("z.txt"))
        }
    }

    @Test func importFailureShowsAnErrorAndReloadsTheWorkspace() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("import-failure")
        let missing = workspace.appendingPathComponent("missing-external.txt")

        await model.importFiles([missing])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.uploadFailed"))
        #expect(model.items.isEmpty)
        #expect(feedback.modal == nil)
    }

    @Test func importCollisionDoesNotReplaceAnExistingEntry() async throws {
        let (model, feedback, _, workspace) = try await openWorkspace("import-collision")
        let existing = try TestDirectory.write("keep", to: "settings.txt", in: workspace)
        let sources = try TestDirectory.make("files-action-import-collision")
        let source = try TestDirectory.write("incoming", to: "settings.txt", in: sources)
        await model.reload()

        await model.importFiles([source])

        let error = await FeedbackDriver.error(feedback)
        #expect(error?.title == L10n.t("files.toast.uploadFailed"))
        #expect(try String(contentsOf: existing, encoding: .utf8) == "keep")
        #expect(model.selection.isEmpty)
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

    private func confirmationRequest(_ feedback: FeedbackCenter) async -> FeedbackCenter.ConfirmRequest? {
        for _ in 0..<200 {
            if case .confirm(let request) = feedback.modal { return request }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }

    private struct PasteboardRepresentation {
        let type: NSPasteboard.PasteboardType
        let data: Data
    }

    private func withActionPasteboard(operation: () -> Void) {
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
        operation()
    }
}
// swiftlint:enable type_body_length
