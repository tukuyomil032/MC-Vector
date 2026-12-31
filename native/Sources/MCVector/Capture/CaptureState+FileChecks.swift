// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import Foundation
    import FilesKit
    import GlassKit
    import MCVectorAssistant
    import MCVectorCore
    import Quartz

    extension CaptureState {
        @MainActor
        static func verifyEditor(app: AppState) async {
            // Editor saving rules through the FFI, logged for capture.sh.
            let server = "server-1"
            func bytes(_ relative: String) -> [UInt8] {
                guard let url = try? CoreClient.fileEntryURL(serverID: server, relative: relative),
                    let data = try? Data(contentsOf: url)
                else { return [] }
                return Array(data)
            }
            do {
                var document = try await CoreClient.readTextDocument(
                    serverID: server, relative: "bom-crlf.properties")
                document.text = "motd=Edited\nserver-port=25565\n"
                try await CoreClient.writeTextDocument(
                    serverID: server, relative: "bom-crlf.properties", document: document)
                let expected = Array("\u{FEFF}motd=Edited\r\nserver-port=25565\r\n".utf8)
                signal("[capture] bom+crlf edit kept: \(bytes("bom-crlf.properties") == expected)")
                check("bom+crlf kept", bytes("bom-crlf.properties") == expected)

                let mixed = try await CoreClient.readTextDocument(serverID: server, relative: "editor/mixed.txt")
                check("mixed read", mixed.mixedLineEndings)
                signal("[capture] mixed read: ending=\(mixed.lineEnding) mixed=\(mixed.mixedLineEndings)")
                try await CoreClient.writeTextDocument(
                    serverID: server, relative: "editor/mixed.txt", document: mixed)
                signal(
                    "[capture] mixed saved as crlf: \(bytes("editor/mixed.txt") == Array("a\r\nb\r\nc\r\n".utf8))")
                check("mixed saved as crlf", bytes("editor/mixed.txt") == Array("a\r\nb\r\nc\r\n".utf8))
            } catch {
                check("editor round trip", false, error.code)
                signal("[capture] editor round trip failed: \(error.code)")
            }
            await verifyEditorLimits(server: server)
            app.navigate(to: .files)
        }

        /// The main window's red button with unsaved edits, alone and with Settings open (the app
        /// then goes on running): the window stays and asks, and Cancel keeps the edits.
        @MainActor
        static func verifyClosingWithUnsavedEdits(app: AppState, settingsOpen: Bool) async {
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                return check("close unsaved: main window", false, "none")
            }
            FilesView.capturePreset = .init(openFile: "server.properties")
            FileEditorView.captureScript = .init(type: "x")
            app.navigate(to: .files)
            let typed = await waitForCaptureCondition(attempts: 80) { app.hasUnsavedEditor }
            check("close unsaved: edited", typed)
            if settingsOpen {
                app.openSettings(.app(.general))
                let opened = await waitForCaptureCondition {
                    NSApp.windows.contains { $0.isVisible && $0 !== main && $0.frame.width > 500 }
                }
                check("close unsaved: settings open", opened)
            }
            main.performClose(nil)
            let asked = await waitForCaptureCondition { main.attachedSheet != nil || NSApp.modalWindow != nil }
            check("close unsaved: asks", asked, "nothing asked")
            check("close unsaved: window stays", main.isVisible, "the main window is gone")
            check("close unsaved: edits kept", app.hasUnsavedEditor, "the edits are forgotten")
            guard settingsOpen else { return }
            // Alone, giving the edits up would quit; with Settings open only this window closes.
            press(L10n.t("files.confirm.discardButton"), in: main.attachedSheet)
            let closed = await waitForCaptureCondition { !main.isVisible }
            check("close unsaved: discarding closes", closed, "the window is still open")
        }

        /// The editor's question when the file changed on disk, and Reload.
        @MainActor
        static func verifySavingAChangedFile(app: AppState, answers: Bool) async {
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                return check("changed file: main window", false, "none")
            }
            FilesView.capturePreset = .init(openFile: "server.properties")
            FileEditorView.captureScript = .init(type: "x")
            app.navigate(to: .files)
            let typed = await waitForCaptureCondition(attempts: 80) { app.hasUnsavedEditor }
            check("changed file: edited", typed)
            let outside = "motd=changed outside\nserver-port=25565\n"
            guard let file = try? CoreClient.fileEntryURL(serverID: "server-1", relative: "server.properties") else {
                return check("changed file: path", false)
            }
            try? Data(outside.utf8).write(to: file)
            // Through the question on closing: its Save is followed at once by the next question.
            main.performClose(nil)
            _ = await waitForCaptureCondition { main.attachedSheet != nil }
            press(L10n.t("common.save"), in: main.attachedSheet)
            let reload = L10n.t("native.files.editor.reload")
            let asked = await waitForCaptureCondition(attempts: 50) { button(reload, in: main.attachedSheet) != nil }
            check("changed file: asks before saving", asked, "nothing asked")
            check(
                "changed file: suggestions closed",
                EditorAssistController.current?.textViewForCapture?.isCompletionActive == false)
            check("changed file: not written yet", (try? String(contentsOf: file, encoding: .utf8)) == outside)
            guard answers else { return }
            press(reload, in: main.attachedSheet)
            let reloaded = await waitForCaptureCondition { !app.hasUnsavedEditor }
            check("changed file: reloaded", reloaded, "still unsaved")
            check("changed file: window stays", main.isVisible)
            check("changed file: kept", (try? String(contentsOf: file, encoding: .utf8)) == outside)
        }

        @MainActor
        private static func button(_ title: String, in window: NSWindow?) -> NSButton? {
            func find(in view: NSView) -> NSButton? {
                if let button = view as? NSButton, button.title == title { return button }
                return view.subviews.lazy.compactMap(find).first
            }
            return window?.contentView.flatMap(find)
        }

        @MainActor
        private static func press(_ title: String, in window: NSWindow?) {
            let found = button(title, in: window)
            check("button \(title)", found != nil, "not in the alert")
            found?.performClick(nil)
        }

        @MainActor
        private static func verifyEditorLimits(server: String) async {
            let listing = (try? await CoreClient.listFiles(serverID: server, relative: "editor")) ?? []
            for name in ["size-under.txt", "size-limit.txt", "size-over.txt", "not-utf8.txt"] {
                guard let item = listing.first(where: { $0.name == name }) else {
                    signal("[capture] \(name): missing")
                    check(name, false, "missing fixture")
                    continue
                }
                let document = EditorDocument(
                    serverID: server, relativePath: "editor/\(name)", fileName: name, size: item.size
                )
                await document.load()
                let phase =
                    switch document.phase {
                    case .ready: "ready"
                    case .unsupported: "unsupported"
                    case .failed: "failed"
                    case .loading: "loading"
                    }
                signal("[capture] \(name) (\(item.size) bytes): \(phase)")
                let expected = ["size-under.txt", "size-limit.txt"].contains(name) ? "ready" : "unsupported"
                check(name, phase == expected, "expected \(expected), got \(phase)")
            }
        }

        /// FilesKit's icons and the app's ship in the app and resolve to images.
        @MainActor
        static func verifyFileIcons() {
            let resolver = MinecraftIcons.resolver
            let appNamed = Set(MinecraftIcons.folders.values).union(MinecraftIcons.extensions.values)
            let appMissing = appNamed.filter { resolver.image($0) == nil }.sorted()
            check("app file icons ship", appMissing.isEmpty, "missing: \(appMissing.joined(separator: ", "))")
            let files = [
                "server.properties": "settings", "Bukkit.YML": "yaml", "paper.jar": "java", "r.0.0.mca": "minecraft",
            ]
            let folders = [
                "plugins": "folder-plugin", "Logs": "folder-log", "world": "mcv-folder-world",
                "DIM-1": "mcv-folder-world-nether",
            ]
            for (name, icon) in files { checkIcon(name, isDirectory: false, icon) }
            for (name, icon) in folders { checkIcon(name, isDirectory: true, icon) }
            for isDirectory in [true, false] {
                check(
                    "plain icon ships, folder=\(isDirectory)",
                    resolver.resolvedImage(for: "unknown", isDirectory: isDirectory) != nil)
            }
        }

        private static func checkIcon(_ name: String, isDirectory: Bool, _ icon: String) {
            let actual = MinecraftIcons.resolver.resolvedName(for: name, isDirectory: isDirectory)
            check("file icon \(name)", actual == icon, "got \(actual), expected \(icon)")
            check(
                "file icon \(name) ships",
                MinecraftIcons.resolver.resolvedImage(for: name, isDirectory: isDirectory) != nil)
        }

        /// Quick Look on the fixture's files, in the real panel.
        @MainActor
        static func verifyQuickLook() async {
            let model = FilesHost(serverID: "server-1").model
            await model.reload()
            model.selection = ["server.properties"]
            model.toggleQuickLook()
            // QLPreviewPanel.shared() would create the panel, so ask only once it exists.
            func isOpen() -> Bool {
                QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
            }
            let opened = await waitForCaptureCondition { isOpen() }
            check("quick look: opens", opened)
            check(
                "quick look: panel reads it", QLPreviewPanel.shared()?.currentPreviewItem != nil,
                "the panel has no current item")
            model.toggleQuickLook()
            // The panel stays visible while it animates closed; a fixed 400 ms was too short on CI.
            let closed = await waitForCaptureCondition { !isOpen() }
            check("quick look: closes", closed, "the panel is still visible after 3 s")
        }

        /// level.dat as a tree (search and tag paths), the world summary and a
        /// region file's chunk count, on the fixture's world.
        @MainActor
        static func verifyNbt() async {
            let tree = NbtTreeModel(serverID: "server-1", relativePath: "world/level.dat")
            await tree.load()
            check("nbt: level.dat reads", tree.phase == .ready, "\(tree.phase)")
            let names = tree.rows.map(\.node.name)
            check("nbt: opens two levels", names.contains("Data") && names.contains("LevelName"), "\(names)")
            tree.query = "seed"
            let seed = tree.rows.first { $0.node.name == "seed" }
            check("nbt: search finds seed", seed?.node.value == "12345", "\(tree.rows.map(\.node.name))")
            check(
                "nbt: tag path", seed.map { tree.path(of: $0.id) } == "Data.WorldGenSettings.seed",
                seed.map { tree.path(of: $0.id) } ?? "no seed row")

            let world = try? await CoreClient.readWorldInfo(serverID: "server-1", relative: "world")
            check("world: name", world?.levelName == "E2E World", "\(String(describing: world))")
            check("world: seed and mode", world?.seed == 12345 && world?.gameType == 1)
            check("world: version", world?.versionName == "1.21.10")
            do throws(CoreError) {
                let none = try await CoreClient.readWorldInfo(serverID: "server-1", relative: "plugins")
                check("world: plain folder is not a world", none == nil, "\(String(describing: none))")
            } catch {
                check("world: plain folder is not a world", false, error.uiText)
            }
            let chunks = try? await CoreClient.countRegionChunks(
                serverID: "server-1", relative: "world/region/r.0.0.mca")
            check("region: chunk count", chunks == 2, "\(String(describing: chunks))")
        }

        @MainActor
        static func verifyFiles(app: AppState) async {
            await verifyNbt()
            verifyFileIcons()
            await verifyQuickLook()
            // Real file operations through the FFI, logged for capture.sh.
            let server = "server-1"
            func step(_ label: String, expectsError: Bool = false, _ work: () async throws -> Void) async {
                do {
                    try await work()
                    signal("[capture] \(label): ok")
                    check(label, !expectsError, "expected an error")
                } catch {
                    check(label, expectsError, "\(error)")
                    signal("[capture] \(label): \((error as? CoreError)?.code ?? "\(error)")")
                }
            }
            await step("create folder") {
                try await CoreClient.createFileEntry(serverID: server, parent: "", name: "notes", isDirectory: true)
            }
            await step("create file") {
                try await CoreClient.createFileEntry(
                    serverID: server, parent: "notes", name: "todo.txt", isDirectory: false)
            }
            await step("create existing file", expectsError: true) {
                try await CoreClient.createFileEntry(
                    serverID: server, parent: "", name: "server.properties", isDirectory: false)
            }
            await step("rename") {
                try await CoreClient.renameFileEntry(
                    serverID: server, relative: "notes/todo.txt", newName: "done.txt")
            }
            await step("rename onto existing", expectsError: true) {
                try await CoreClient.renameFileEntry(serverID: server, relative: "notes", newName: "config")
            }
            await step("move") {
                try await CoreClient.moveFileEntries(serverID: server, entries: ["notes"], destination: "plugins")
            }
            await step("bad name", expectsError: true) {
                try await CoreClient.createFileEntry(serverID: server, parent: "", name: "a/b", isDirectory: false)
            }
            await step("delete") {
                try await CoreClient.deleteFileEntries(serverID: server, entries: ["plugins/notes"])
            }
            await verifyFileRoundTrip(server: server)
            await step("non-UTF-8 refused", expectsError: true) {
                _ = try await CoreClient.readTextDocument(serverID: server, relative: "editor/not-utf8.txt")
            }
            await verifyArchives(server: server)
            await verifyFileActions(server: server)
            let listing = (try? await CoreClient.listFiles(serverID: server, relative: "")) ?? []
            signal(
                "[capture] root: \(listing.map { $0.isDirectory ? $0.name + "/" : $0.name }.joined(separator: " "))"
            )
            app.navigate(to: .files)
            await verifyAssistantChange(app: app, server: server)
        }

        /// A file the assistant makes shows in the open list, which keeps its folder and selection.
        @MainActor
        private static func verifyAssistantChange(app: AppState, server: String) async {
            let name = "assistant-note.txt"
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
                "mcvector-e2e-\(UUID().uuidString)", isDirectory: true)
            let suite = "mcvector-e2e-assistant"
            guard let defaults = UserDefaults(suiteName: suite) else { return }
            defer {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: folder)
            }
            func wait(_ isDone: () -> Bool) async -> Bool {
                for _ in 0..<250 {
                    if isDone() { return true }
                    try? await Task.sleep(for: .milliseconds(20))
                }
                return false
            }

            let model = app.files(for: server).model
            guard await wait({ model.items.contains { $0.name == "eula.txt" } }) else {
                check("assistant change: the list is shown", false)
                return
            }
            model.selection = ["eula.txt"]
            let path = model.path
            let settings = AssistantSettings(defaults: defaults)
            settings.defaultProvider = .claude
            let sessions = AssistantSessions(
                app: app, runtime: ServerRuntime(feedback: FeedbackCenter()), settings: settings,
                store: ConversationStore(rootDirectory: folder))
            sessions.newConversation(for: server)
            var session: AssistantSession?
            _ = await wait {
                if case .ready(let ready) = sessions.state(for: server) { session = ready }
                return session != nil
            }
            do {
                let result = try await session?.callToolForCapture(
                    "create_file_entry",
                    arguments: .object(["parent": .string(""), "name": .string(name), "directory": .bool(false)]))
                check("assistant change: the tool ran", result?.isError == false, result?.text ?? "no session")
            } catch {
                check("assistant change: the tool ran", false, "\(error)")
            }
            let isListed = await wait { model.items.contains { $0.name == name } }
            check("assistant change: the new file is listed", isListed)
            check(
                "assistant change: folder and selection are kept",
                model.path == path && model.selection == ["eula.txt"], "\(model.path) \(model.selection)")
            await sessions.endAll()
            try? await CoreClient.deleteFileEntries(serverID: server, entries: [name])
        }

        @MainActor
        private static func verifyFileRoundTrip(server: String) async {
            let url = try? CoreClient.fileEntryURL(serverID: server, relative: "bom-crlf.properties")
            let original = url.flatMap { try? Data(contentsOf: $0) }
            do {
                let document = try await CoreClient.readTextDocument(
                    serverID: server, relative: "bom-crlf.properties")
                signal(
                    "[capture] document bom=\(document.hasBom) ending=\(document.lineEnding)"
                        + " text=\(document.text.debugDescription)"
                )
                try await CoreClient.writeTextDocument(
                    serverID: server, relative: "bom-crlf.properties", document: document)
                check("round trip", true)
            } catch {
                check("round trip", false, "\(error)")
            }
            let after = url.flatMap { try? Data(contentsOf: $0) }
            signal("[capture] bytes unchanged=\(original == after && original != nil)")
            check("bytes unchanged", original == after && original != nil)
        }

        @MainActor
        private static func verifyArchives(server: String) async {
            do {
                let sourceURL = try CoreClient.fileEntryURL(serverID: server, relative: "config/paper.yml")
                let original = try Data(contentsOf: sourceURL)
                let before = try await CoreClient.listFiles(serverID: server, relative: "")
                let first = try await CoreClient.compressFileEntries(serverID: server, parent: "", names: ["config"])
                check("compress first", first == "config.zip", "returned \(first)")
                let second = try await CoreClient.compressFileEntries(serverID: server, parent: "", names: ["config"])
                check("compress second", second == "config 2.zip", "returned \(second)")
                let extracted = try await CoreClient.extractFileEntry(serverID: server, relative: first)
                let listing = try await CoreClient.listFiles(serverID: server, relative: "")
                check(
                    "extract new folder",
                    !before.contains(where: { $0.name == extracted })
                        && listing.contains(where: { $0.name == extracted && $0.isDirectory }),
                    "returned \(extracted)")
                check("extract preserves config", try Data(contentsOf: sourceURL) == original)
                let extractedURL = try CoreClient.fileEntryURL(
                    serverID: server, relative: "\(extracted)/config/paper.yml")
                check("extract contents", try Data(contentsOf: extractedURL) == original)
                let copies = try await CoreClient.duplicateFileEntries(
                    serverID: server, parent: "", names: ["server.properties"])
                check("duplicate name", copies == ["server copy.properties"], "returned \(copies)")
                let source = try CoreClient.fileEntryURL(serverID: server, relative: "server.properties")
                let copy = try CoreClient.fileEntryURL(serverID: server, relative: "server copy.properties")
                check("duplicate contents", try Data(contentsOf: source) == Data(contentsOf: copy))
            } catch {
                check("archive and duplicate operations", false, "\(error)")
            }
        }
    }
#endif
