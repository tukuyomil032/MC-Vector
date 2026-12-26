// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import FilesKit
    import AppKit
    import Foundation
    import GlassKit
    import MCVectorCore

    /// The folder VERIFY-files acts in, and its subfolders.
    private struct FileActionFixture {
        let name = "capture-file-actions"
        let folder: URL
        var folderA: URL { folder.appendingPathComponent("folder-a", isDirectory: true) }
        var folderB: URL { folder.appendingPathComponent("folder-b", isDirectory: true) }
        var copyDestination: URL { folder.appendingPathComponent("copy-destination", isDirectory: true) }
        var moveDestination: URL { folder.appendingPathComponent("move-destination", isDirectory: true) }

        func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
        func names(in folder: URL) -> [String] {
            (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        }
        func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

        /// The files and folders each check starts from.
        func create() throws {
            let fileManager = FileManager.default
            for directory in [folderA, folderB, copyDestination, moveDestination] {
                try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            for name in [
                "copy-source.txt", "group-one.txt", "group-two.txt", "move-undo.txt", "rename-before.txt",
                "trash-undo.txt",
            ] {
                try Data("fixture: \(name)\n".utf8).write(to: file(name))
            }
            try Data("paste move\n".utf8).write(to: folderA.appendingPathComponent("move-source.txt"))
            try Data("settings:\n  enabled: true\n    broken: true\n".utf8).write(to: file("broken.yml"))
            try Data("settings:\n  enabled: true\n".utf8).write(to: file("valid.yml"))
            try Data("fixture jar\n".utf8).write(to: file("unsupported.jar"))
        }
    }

    extension CaptureState {
        /// Copy, paste, move here, new folder with selection, undo and redo,
        /// and Check Format, on real files in the fixture server.
        @MainActor
        static func verifyFileActions(server: String) async {
            let root: URL
            do throws(CoreError) {
                root = try CoreClient.fileEntryURL(serverID: server, relative: "")
            } catch {
                check("files: action fixture root", false, "\(error)")
                return
            }
            let fixture = FileActionFixture(
                folder: root.appendingPathComponent("capture-file-actions", isDirectory: true))
            defer {
                NSPasteboard.general.clearContents()
                try? FileManager.default.removeItem(at: fixture.folder)
            }
            do {
                try fixture.create()
            } catch {
                check("files: create action fixtures", false, "\(error)")
                return
            }

            let host = FilesHost(serverID: server)
            let model = host.model
            let feedback = FeedbackCenter()
            host.feedback = feedback
            model.navigate(to: [fixture.name])
            await model.reload()

            await verifyPaste(model, fixture)
            await verifyMoveAndRename(model, feedback, fixture)
            await verifyNewFolderWithSelection(model, feedback, fixture)
            await verifyTrashUndo(model, feedback, fixture)
            await verifyCheckFormat(host)
        }

        @MainActor
        private static func verifyPaste(_ model: FilesModel, _ fixture: FileActionFixture) async {
            model.copyItems(["copy-source.txt"])
            let copiedURLs = pasteboardFileURLs()
            let source = fixture.file("copy-source.txt")
            check(
                "files: copyItems places the real file URL on pasteboard",
                copiedURLs.contains(source) && fixture.exists(source),
                "pasteboard=\(copiedURLs.map(\.path)) source=\(source.path)"
            )

            model.navigate(to: [fixture.name, "copy-destination"])
            await model.paste(move: false)
            let firstPasteURL = fixture.copyDestination.appendingPathComponent(source.lastPathComponent)
            check(
                "files: paste copy to another folder keeps both files",
                fixture.exists(source) && fixture.exists(firstPasteURL),
                "source=\(fixture.exists(source)) destination=\(firstPasteURL.path)"
            )
            // FilesKit's text, " copy" or " のコピー", so any second name that keeps the extension will do.
            let stem = source.deletingPathExtension().lastPathComponent
            let before = Set(fixture.names(in: fixture.copyDestination))
            await model.paste(move: false)
            let added = Set(fixture.names(in: fixture.copyDestination)).subtracting(before)
            check(
                "files: repeated paste uses Finder copy name",
                fixture.exists(source) && fixture.exists(firstPasteURL) && added.count == 1
                    && added.allSatisfy { $0.hasPrefix(stem + " ") && $0.hasSuffix(".\(source.pathExtension)") },
                "added=\(added)"
            )

            model.navigate(to: [fixture.name, "folder-a"])
            await model.reload()
            model.copyItems(["move-source.txt"])
            model.navigate(to: [fixture.name, "folder-b"])
            await model.paste(move: true)
            let movedSource = fixture.folderA.appendingPathComponent("move-source.txt")
            let movedDestination = fixture.folderB.appendingPathComponent("move-source.txt")
            check(
                "files: paste move transfers the fixture file",
                !fixture.exists(movedSource) && fixture.exists(movedDestination),
                "source=\(fixture.exists(movedSource)) destination=\(fixture.exists(movedDestination))"
            )
        }

        @MainActor
        private static func verifyMoveAndRename(
            _ model: FilesModel, _ feedback: FeedbackCenter, _ fixture: FileActionFixture
        ) async {
            model.navigate(to: [fixture.name])
            await model.reload()
            await model.move(["\(fixture.name)/move-undo.txt"], to: [fixture.name, "move-destination"])
            let moveSource = fixture.file("move-undo.txt")
            let moveTarget = fixture.moveDestination.appendingPathComponent("move-undo.txt")
            check("files: move action", !fixture.exists(moveSource) && fixture.exists(moveTarget))
            model.undoManager.undo()
            check("files: undo move", fixture.exists(moveSource) && !fixture.exists(moveTarget))
            model.undoManager.redo()
            check("files: redo move", !fixture.exists(moveSource) && fixture.exists(moveTarget))

            let renameTask = Task { await model.rename("rename-before.txt") }
            let renamePrompt = await resolvePrompt(feedback, with: "rename-after.txt")
            await renameTask.value
            let renameSource = fixture.file("rename-before.txt")
            let renameTarget = fixture.file("rename-after.txt")
            check(
                "files: rename action",
                renamePrompt && !fixture.exists(renameSource) && fixture.exists(renameTarget),
                "prompt resolved=\(renamePrompt)"
            )
            model.undoManager.undo()
            check("files: undo rename", fixture.exists(renameSource) && !fixture.exists(renameTarget))
            model.undoManager.redo()
            check("files: redo rename", !fixture.exists(renameSource) && fixture.exists(renameTarget))
        }

        @MainActor
        private static func verifyNewFolderWithSelection(
            _ model: FilesModel, _ feedback: FeedbackCenter, _ fixture: FileActionFixture
        ) async {
            let grouped = ["group-one.txt", "group-two.txt"]
            let groupingTask = Task { await model.newFolderWithSelection(Set(grouped)) }
            let groupingPrompt = await resolvePrompt(feedback)
            await groupingTask.value
            func holdsBoth(_ url: URL) -> Bool {
                let children = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
                return grouped.allSatisfy(children.contains)
            }
            let groupFolder =
                (try? FileManager.default.contentsOfDirectory(
                    at: fixture.folder, includingPropertiesForKeys: [.isDirectoryKey]))?
                .first { candidate in
                    (try? candidate.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                        && holdsBoth(candidate)
                }
            let originalsRemain = grouped.contains { fixture.exists(fixture.file($0)) }
            check(
                "files: newFolderWithSelection groups both files",
                groupingPrompt && groupFolder != nil && !originalsRemain,
                "folder=\(String(describing: groupFolder?.lastPathComponent)) prompt=\(groupingPrompt)"
            )
            model.undoManager.undo()
            check(
                "files: undo newFolderWithSelection",
                groupFolder.map { !fixture.exists($0) } == true
                    && grouped.allSatisfy { fixture.exists(fixture.file($0)) }
            )
            model.undoManager.redo()
            check(
                "files: redo newFolderWithSelection",
                groupFolder.map { fixture.exists($0) && holdsBoth($0) } == true
                    && !grouped.contains { fixture.exists(fixture.file($0)) }
            )
        }

        /// ~/.Trash cannot be listed without Full Disk Access, so these look
        /// at the source path: gone, back, gone again, back for cleanup.
        @MainActor
        private static func verifyTrashUndo(
            _ model: FilesModel, _ feedback: FeedbackCenter, _ fixture: FileActionFixture
        ) async {
            let trashName = "trash-undo.txt"
            let trashSource = fixture.file(trashName)
            let trashTask = Task { await model.trash([trashName]) }
            let trashConfirmed = await resolveConfirmation(feedback)
            await trashTask.value
            let trashed = trashConfirmed && !fixture.exists(trashSource)
            check("files: trash action moves file to Trash", trashed)
            guard trashed else {
                check("files: undo trash restores source", false, "Trash action did not move the fixture")
                check("files: redo trash", false, "Trash action did not move the fixture")
                return
            }
            model.undoManager.undo()
            let restoredFromTrash = fixture.exists(trashSource)
            check("files: undo trash restores source", restoredFromTrash)
            guard restoredFromTrash else {
                check("files: redo trash", false, "undo did not restore the source file")
                return
            }
            model.undoManager.redo()
            check("files: redo trash", !fixture.exists(trashSource))
            if !fixture.exists(trashSource) { model.undoManager.undo() }
            check("files: restore trash fixture for cleanup", fixture.exists(trashSource))
        }

        @MainActor
        private static func verifyCheckFormat(_ host: FilesHost) async {
            switch await host.validate("broken.yml") {
            case .problems(let problems):
                check("files: validate broken YAML", problems.contains { $0.line == 3 }, "problems=\(problems)")
            case .ok:
                check("files: validate broken YAML", false, "expected a line 3 syntax problem")
            case .unsupported:
                check("files: validate broken YAML", false, "YAML reported unsupported")
            }
            let validYAML = await host.validate("valid.yml")
            if case .ok = validYAML {
                check("files: validate valid YAML", true)
            } else {
                check("files: validate valid YAML", false, "got \(validYAML)")
            }
            let jarValidation = await host.validate("unsupported.jar")
            if case .unsupported = jarValidation {
                check("files: jar validation is unsupported", true)
            } else {
                check("files: jar validation is unsupported", false, "got \(jarValidation)")
            }
        }

        /// FILES-finderpaste: copies a real file the way Finder reads it, and
        /// trashes and restores one, logging where it went.
        @MainActor
        static func showFilesFinderPaste(app: AppState, feedback: FeedbackCenter) async {
            let server = "server-1"
            app.navigate(to: .files)
            let host = app.files(for: server)
            let model = host.model
            host.feedback = feedback
            model.navigate(to: [])
            await model.reload()

            guard let fixtureURL = try? CoreClient.fileEntryURL(serverID: server, relative: "server.jar") else {
                GlassDebug.log("capture.files", "copyItems fixture=server.jar url=missing")
                check("FILES-finderpaste fixture", false, "server.jar not available")
                return
            }
            model.copyItems(["server.jar"])
            let pasteboardURL = pasteboardFileURLs().first
            let pasteboardReadsFixture =
                pasteboardURL?.standardizedFileURL == fixtureURL.standardizedFileURL
                && FileManager.default.fileExists(atPath: fixtureURL.path)
            GlassDebug.log(
                "capture.files",
                "copyItems fixture=\(fixtureURL.path) pasteboard=\(pasteboardURL?.path ?? "missing") "
                    + "readable=\(pasteboardReadsFixture)"
            )
            check("FILES-finderpaste Finder reads fixture URL", pasteboardReadsFixture)

            let trashName = "finderpaste-trash-\(UUID().uuidString).txt"
            let sourceURL = fixtureURL.deletingLastPathComponent().appendingPathComponent(trashName)
            do {
                try Data("finderpaste undo fixture\n".utf8).write(to: sourceURL)
            } catch {
                GlassDebug.log("capture.files", "trash fixture write failed: \(error)")
                check("FILES-finderpaste trash fixture", false, "\(error)")
                return
            }

            let trashTask = Task { await model.trash([trashName]) }
            let confirmed = await resolveConfirmation(feedback)
            await trashTask.value
            let trashed = confirmed && !FileManager.default.fileExists(atPath: sourceURL.path)
            // Listing ~/.Trash needs Full Disk Access; the URL is logged when it can be found.
            let trashURL = findInUserTrash(named: trashName)
            if trashed { model.undoManager.undo() }
            let restored = FileManager.default.fileExists(atPath: sourceURL.path)
            GlassDebug.log(
                "capture.files",
                "trash source=\(sourceURL.path) trashURL=\(trashURL?.path ?? "unlisted") trashed=\(trashed) "
                    + "restored=\(restored)"
            )
            check("FILES-finderpaste trash undo restores fixture", trashed && restored)
            try? FileManager.default.removeItem(at: sourceURL)
            NSPasteboard.general.clearContents()
        }

        @MainActor
        private static func resolvePrompt(_ feedback: FeedbackCenter, with value: String? = nil) async -> Bool {
            for _ in 0..<100 {
                if case .prompt(let request) = feedback.modal {
                    feedback.finishPrompt(value ?? request.defaultValue)
                    return true
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            feedback.finishPrompt(nil)
            return false
        }

        @MainActor
        private static func resolveConfirmation(_ feedback: FeedbackCenter) async -> Bool {
            for _ in 0..<100 {
                if case .confirm = feedback.modal {
                    feedback.finishConfirm(true)
                    return true
                }
                try? await Task.sleep(for: .milliseconds(20))
            }
            feedback.finishConfirm(false)
            return false
        }

        private static func pasteboardFileURLs() -> [URL] {
            (NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: nil) ?? []).compactMap { $0 as? URL }
        }

        private static func findInUserTrash(named name: String) -> URL? {
            let trash = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
                ".Trash", isDirectory: true)
            return (try? FileManager.default.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil))?
                .first { $0.lastPathComponent == name }
        }
    }
#endif
