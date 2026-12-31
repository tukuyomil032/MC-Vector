// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import FilesKit
    import MCVectorAssistant
    import MCVectorCore
    import SwiftUI

    /// The scenes of the tour's pages other than the plugins page.
    extension CaptureState {
        // MARK: Server

        /// Starts a real Paper server: the numbers come alive, then its own log runs by.
        static func filmServer(_ serverID: String, app: AppState, runtime: ServerRuntime, in main: NSWindow) async {
            await pause(1.5)
            let start = L10n.t("server.actions.start")
            guard let button = await find("start", in: main, { buttons(start, in: main).first }) else { return }
            let area = corner(of: main, width: main.frame.width)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.midY - 40))
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                await pointer.move(to: button.center, seconds: 0.85)
                await pause(0.1)
                await pointer.click()
                await pause(0.5)
                await pointer.move(to: CGPoint(x: area.midX + 40, y: area.midY - 60), seconds: 0.9)
                await pause(3)
                // The second row of the sidebar.
                guard let console = row(1, ofTable: 0, in: main) else { return signal("[tour] FAIL no sidebar") }
                await pointer.move(to: CGPoint(x: console.minX + 95, y: console.midY), seconds: 0.85)
                await pointer.click(isTracked: true)
                guard await waitForCaptureCondition(attempts: 20, { app.route == .console }) else {
                    return signal("[tour] FAIL the console did not open")
                }
                await pause(0.4)
                await pointer.move(to: CGPoint(x: area.midX + 90, y: area.midY - 90), seconds: 0.8)
                // Paper says nothing for some seconds while it loads: left out of the clip.
                @MainActor func lines() -> Int { runtime.logs[serverID]?.count ?? 0 }
                @MainActor func isDone() -> Bool {
                    runtime.logs[serverID]?.contains { $0.text.contains("Done (") } == true
                }
                let deadline = CACurrentMediaTime() + 30
                while !isDone(), CACurrentMediaTime() < deadline {
                    let before = lines()
                    await pause(0.6)
                    guard lines() == before, !isDone() else { continue }
                    await leaveOut { _ = await waitForCaptureCondition(attempts: 150) { lines() > before } }
                }
                let started = isDone()
                guard started else { return signal("[tour] FAIL the server did not start") }
                // The clip ships with the app: nothing of the Mac it was made on may be read in it.
                let personal = [NSHomeDirectory(), NSUserName()]
                guard
                    runtime.logs[serverID]?.contains(where: { line in personal.contains { line.text.contains($0) } })
                        != true
                else { return signal("[tour] FAIL the console names a folder of this Mac") }
                await pause(1.6)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        // MARK: Files

        /// Opens a folder, then looks at the same files in other ways.
        static func filmFiles(_ files: FilesModel, in main: NSWindow) async {
            let remembered = rememberedFilesViews()
            defer { restoreFilesViews(remembered) }
            await pause(2)
            let area = corner(of: main)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 70))
            func press(_ mode: FilesViewMode) async -> Bool {
                let name = L10n.t("native.files.view.\(mode.rawValue)")
                guard let button = await find(name, in: main, { buttons(name, in: main).first }) else { return false }
                await pointer.move(to: button.center, seconds: 0.75)
                await pause(0.1)
                await pointer.click()
                guard await waitForCaptureCondition(attempts: 20, { files.viewMode == mode }) else {
                    signal("[tour] FAIL \(mode.rawValue) was not chosen")
                    return false
                }
                return true
            }
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                // The third row: config, logs, plugins.
                guard let folder = row(2, ofTable: 1, in: main) else { return signal("[tour] FAIL no list") }
                await pointer.move(to: CGPoint(x: folder.minX + 110, y: folder.midY), seconds: 0.8)
                await pointer.click(count: 2, isTracked: true)
                guard await waitForCaptureCondition(attempts: 30, { files.path == ["plugins"] }) else {
                    return signal("[tour] FAIL the folder did not open")
                }
                await pause(1)
                // One of FilesKit's own words.
                let back = L10n.language == "ja" ? "戻る" : "Back"
                guard let button = await find(back, in: main, { buttons(back, in: main).first }) else { return }
                await pointer.move(to: button.center, seconds: 0.8)
                await pointer.click()
                await pause(0.5)
                guard await press(.icons) else { return }
                await pause(0.5)
                let icon = "server-icon.png"
                guard let tile = await find(icon, in: main, { buttons(icon, in: main).first }) else { return }
                await pointer.move(to: CGPoint(x: tile.midX + 6, y: tile.midY + 6), seconds: 0.8)
                await pointer.click()
                await pause(0.5)
                guard await press(.gallery) else { return }
                await pause(0.3)
                await pointer.move(to: CGPoint(x: area.midX + 90, y: area.minY + 90), seconds: 0.8)
                await pause(0.8)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        /// The clicks on the view buttons are remembered; whoever uses this Mac keeps their own.
        static func rememberedFilesViews() -> [String: Any] {
            UserDefaults.standard.dictionaryRepresentation().filter { $0.key.hasPrefix("files.view") }
        }

        static func restoreFilesViews(_ remembered: [String: Any]) {
            for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("files.view") {
                UserDefaults.standard.set(remembered[key], forKey: key)
            }
        }

        // MARK: Editor

        /// Types a setting with the help of the suggestions and saves the file.
        static func filmEditor(in main: NSWindow) async {
            guard
                await waitForCaptureCondition(
                    attempts: 100, { EditorAssistController.current?.textViewForCapture?.window != nil }),
                let text = EditorAssistController.current?.textViewForCapture
            else { return signal("[tour] FAIL no editor") }
            await pause(1.5)
            let area = corner(of: main)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 90))
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                // High enough for the suggestions to fit into the picture below it.
                let place = ((text.text ?? "") as NSString).range(of: "gamemode=survival")
                guard place.location != NSNotFound else { return signal("[tour] FAIL no gamemode line") }
                let end = NSRange(location: place.upperBound, length: 0)
                let line = text.firstRect(forCharacterRange: end, actualRange: nil)
                await pointer.move(to: CGPoint(x: line.minX + 60, y: line.midY), seconds: 0.85)
                await pointer.click(isTracked: true)
                main.makeFirstResponder(text)
                text.textSelection = end
                await pause(0.35)
                await typeWords("\n", in: main)
                await pause(0.2)
                await typeWords("hard", in: main, every: 0.13)
                await pause(0.3)
                text.complete(nil)
                await pause(1.3)
                press(key: 36, "\r", in: main)
                await pause(0.5)
                guard text.text?.contains("\nhardcore=\n") == true else {
                    return signal("[tour] FAIL the suggestion was not taken")
                }
                await typeWords("true", in: main, every: 0.12)
                await pause(0.4)
                press(key: 53, "\u{1B}", in: main)
                let save = L10n.t("common.save")
                guard let button = await find(save, in: main, { buttons(save, in: main).first }) else { return }
                await pointer.move(to: button.pressPoint, seconds: 0.8)
                await pause(0.1)
                await pointer.click()
                await pause(1.6)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        // MARK: Backups

        /// Makes a backup of the whole server and sees it join the list.
        static func filmBackups(_ serverID: String, app: AppState, in main: NSWindow) async {
            let isJapanese = L10n.language == "ja"
            let earlier = isJapanese ? "アップデート前.zip" : "Before update.zip"
            _ = try? await CoreClient.createBackup(serverID: serverID, backupName: earlier, compressionLevel: 1).value()
            _ = try? await CoreClient.setBackupMetadata(
                serverID: serverID, backupName: earlier, tags: [isJapanese ? "安定" : "stable"],
                note: isJapanese ? "1.21.10に上げる前" : "Taken before the move to 1.21.10")
            app.navigate(to: .backups)
            let create = BackupsView.createTitle
            guard let button = await find(create, in: main, { buttons(create, in: main).first }) else { return }
            await pause(1.5)
            let area = corner(of: main)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 40, y: area.minY + 110))
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                await pointer.move(to: button.pressPoint, seconds: 0.85)
                await pause(0.1)
                await pointer.click()
                _ = await waitForCaptureCondition { main.attachedSheet != nil }
                main.attachedSheet?.collectionBehavior = NSWindow.staysForFilm
                await pause(0.7)
                if let sheet = main.attachedSheet {
                    await typeWords(isJapanese ? "建築イベント前.zip" : "Before the build event.zip", in: sheet, every: 0.05)
                }
                await pause(0.3)
                let confirm = L10n.t("common.create")
                guard let sheet = main.attachedSheet, let button = buttons(confirm, in: sheet).first else {
                    return signal("[tour] FAIL no sheet")
                }
                await pointer.move(to: button.pressPoint, seconds: 0.7)
                await pause(0.1)
                await pointer.click()
                _ = await waitForCaptureCondition { main.attachedSheet == nil }
                main.looksActive()
                await pointer.move(to: CGPoint(x: area.midX + 40, y: area.minY + 110), seconds: 0.9)
                let restore = L10n.t("backups.actions.restore")
                let made = await waitForCaptureCondition(attempts: 200) { buttons(restore, in: main).count == 2 }
                guard made else { return signal("[tour] FAIL no second backup") }
                await pause(2)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        // MARK: Assistant

        /// Asks for a plugin, reads the approval card and approves it. Only the words of the
        /// conversation are scripted: the card, the search and the installation are the real ones.
        static func filmAssistant(
            _ serverID: String, app: AppState, assistant: AssistantPresentation, in main: NSWindow
        ) async {
            guard #available(macOS 26, *), let session = await conversation(serverID, assistant: assistant) else {
                return signal("[tour] FAIL no conversation")
            }
            let isJapanese = L10n.language == "ja"
            let prompt = isJapanese ? "ワールドをブラウザの地図で見たい" : "I want a map of my world in the browser"
            let input: JSONValue = ["id": "modrinth:swbUV1cr"]
            // Its results give the card the plugin's name and icon.
            _ = try? await session.callToolForCapture(
                "search_plugins", arguments: ["query": "BlueMap", "source": "modrinth"])
            session.model.answerForCapture(in: session.threadID, title: isJapanese ? "ワールドの地図" : "World map") { other in
                Task {
                    await pause(1.2)
                    let tool = "mcp__\(AssistantSessionFactory.mcpServerName)__install_plugin"
                    guard await other.ask(tool: tool, input: input) else { return other.finish() }
                    await other.use(tool: tool, title: tool) {
                        _ = try await session.callToolForCapture("install_plugin", arguments: input)
                    }
                    await other.say(
                        isJapanese
                            ? "「BlueMap」を入れました。次にサーバーを起動すると、ワールドを3Dの地図で見られます。"
                            : "BlueMap is installed. Start the server and your world opens as a 3D map.", seconds: 1.2)
                    other.finish()
                }
            }
            await pause(1.5)
            let area = corner(of: main, width: 925)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX - 20, y: area.minY + 150))
            guard let field = await find("composer", in: main, { elements(.textArea, in: main).last }) else { return }
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                await pointer.move(to: CGPoint(x: field.minX + 110, y: field.midY), seconds: 0.85)
                await pointer.click(isTracked: true)
                await pause(0.2)
                await typeWords(prompt, in: main, every: isJapanese ? 0.09 : 0.045)
                await pause(0.3)
                let send = L10n.t("native.assistant.composer.send.label")
                guard let button = await find(send, in: main, { buttons(send, in: main).first }) else { return }
                await pointer.move(to: button.center, seconds: 0.7)
                await pointer.click()
                let approve = L10n.t("native.assistant.approval.option.approve")
                guard await find(approve, in: main, attempts: 150, { buttons(approve, in: main).first }) != nil else {
                    return
                }
                await pause(1.4)
                guard let button = buttons(approve, in: main).first else { return signal("[tour] FAIL the card left") }
                await pointer.move(to: button.pressPoint, seconds: 0.8)
                await pause(0.1)
                await pointer.click()
                let done = await waitForCaptureCondition(attempts: 200) {
                    session.runtime.approvals.isEmpty && !session.runtime.isRunning
                }
                guard done else { return signal("[tour] FAIL the turn did not end") }
                await pause(1.6)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        @available(macOS 26, *)
        static func conversation(
            _ serverID: String, assistant: AssistantPresentation
        ) async -> AssistantSession? {
            for _ in 0..<200 {
                if let sessions = assistant.sessionsStorage as? AssistantSessions,
                    case .ready(let session) = sessions.state(for: serverID)
                {
                    return session
                }
                await pause(0.1)
            }
            return nil
        }

        /// Where a row of a SwiftUI List or Table is on screen: their rows are not in the
        /// accessibility tree. Tables are counted from the left of the window.
        private static func row(_ index: Int, ofTable table: Int, in main: NSWindow) -> CGRect? {
            var tables: [NSTableView] = []
            var queue = [main.contentView].compactMap { $0 }
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let table = view as? NSTableView, !table.isHiddenOrHasHiddenAncestor { tables.append(table) }
                queue += view.subviews
            }
            func frame(_ view: NSView, _ rect: CGRect) -> CGRect { main.convertToScreen(view.convert(rect, to: nil)) }
            tables.sort { frame($0, $0.bounds).minX < frame($1, $1.bounds).minX }
            guard tables.indices.contains(table) else { return nil }
            let place = tables[table]
            // A section without a title is a row of no height.
            let rows = (0..<place.numberOfRows).lazy.map { place.rect(ofRow: $0) }.filter { $0.height > 1 }
            return rows.dropFirst(index).first.map { frame(place, $0) }
        }

        /// Waits for something on screen. A scene that misses it reports what there is instead.
        static func find(
            _ name: String, in main: NSWindow, attempts: Int = 60, _ place: () -> CGRect?
        ) async -> CGRect? {
            var found: CGRect?
            _ = await waitForCaptureCondition(attempts: attempts) {
                found = place()
                return found != nil
            }
            if found == nil {
                signal("[tour] FAIL no \(name)")
                signal("[capture] film sees \(describeElements(of: main))")
            }
            return found
        }
    }

    extension CGRect {
        var center: CGPoint { CGPoint(x: midX, y: midY) }
    }
#endif
