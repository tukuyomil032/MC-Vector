// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import FilesKit
    import GlassKit
    import MCVectorCore
    import Quartz
    import SwiftUI

    /// The scenes that `scripts/tour-videos.sh --whats-new <version>` records for the window of the
    /// new features. That window covers the two upper corners and fades the lowest part.
    extension CaptureState {
        /// Whether there is such a scene.
        static func showWhatsNewFilm(
            _ id: String, app: AppState, assistant: AssistantPresentation, in main: NSWindow, server serverID: String
        ) -> Bool {
            switch id {
            case "NEWFILM-files":
                resizeMainWindow(to: CGSize(width: 980, height: 520))
                FilesView.capturePreset = .init(viewMode: .icons, grouping: .kind)
                app.navigate(to: .files)
                Task { await filmNewFiles(app.files(for: serverID).model, in: main) }
            case "NEWFILM-assistant":
                resizeMainWindow(to: CGSize(width: 1220, height: 505))
                FilesView.capturePreset = .init(openFile: "server.properties")
                app.navigate(to: .files)
                assistant.isOpen = true
                Task { await filmNewAssistant(serverID, assistant: assistant, in: main) }
            case "NEWFILM-apple-intelligence":
                resizeMainWindow(to: CGSize(width: 1220, height: 505))
                FilesView.capturePreset = .init(path: ["plugins"], viewMode: .icons)
                app.navigate(to: .files)
                assistant.isOpen = true
                Task { await filmAppleIntelligence(serverID, assistant: assistant, in: main) }
            case "NEWFILM-editor":
                resizeMainWindow(to: CGSize(width: 980, height: 520))
                FilesView.capturePreset = .init(openFile: "server.properties")
                app.navigate(to: .files)
                Task { await filmNewEditor(in: main) }
            case "NEWFILM-liquid-glass":
                resizeMainWindow(to: CGSize(width: 1080, height: 600))
                app.navigate(to: .plugins)
                Task { await filmLiquidGlass(app, serverID: serverID, in: main) }
            case "NEWFILM-toolbar":
                resizeMainWindow(to: CGSize(width: 1140, height: 620))
                // The editor's items are found by the places GlassKit notes for its traces.
                if GlassDebug.sink == nil { GlassDebug.sink = { _ in } }
                FilesView.capturePreset = .init(selection: ["server-icon.png"], viewMode: .icons)
                app.navigate(to: .files)
                Task { await filmToolbar(app.files(for: serverID).model, in: main) }
            default:
                return false
            }
            return true
        }

        /// The clicks of a scene are remembered like any others; whoever uses this Mac keeps their own.
        static func keepingSettings(_ prefix: String, during scene: @MainActor () async -> Void) async {
            let defaults = UserDefaults.standard
            let domain = Bundle.main.bundleIdentifier ?? ""
            func saved() -> [String: Any] {
                (defaults.persistentDomain(forName: domain) ?? [:]).filter { $0.key.hasPrefix(prefix) }
            }
            let before = saved()
            await scene()
            for key in Set(saved().keys).union(before.keys) { defaults.set(before[key], forKey: key) }
        }

        /// The popover that is open over a window: it is a window of its own.
        static func popover(over main: NSWindow) async -> NSWindow? {
            var found: NSWindow?
            _ = await waitForCaptureCondition(attempts: 40) {
                found = NSApp.windows.first {
                    $0.isVisible && $0 !== main && String(describing: type(of: $0)).contains("Popover")
                }
                return found != nil
            }
            if found == nil { signal("[tour] FAIL no popover") }
            found?.collectionBehavior = NSWindow.staysForFilm
            return found
        }

        // MARK: Editor

        /// Reads what a setting does, then picks another value from the ones it can have.
        private static func filmNewEditor(in main: NSWindow) async {
            guard
                await waitForCaptureCondition(
                    attempts: 100, { EditorAssistController.current?.textViewForCapture?.window != nil }),
                let text = EditorAssistController.current?.textViewForCapture
            else { return signal("[tour] FAIL no editor") }
            await pause(1.5)
            func place(of words: String) -> NSRange { ((text.text ?? "") as NSString).range(of: words) }
            // Below the toolbar, so that the list is clear of the part that fades.
            let area = corner(of: main).offsetBy(dx: 0, dy: -50)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 120))
            func rest(on key: String) async -> Bool {
                let range = place(of: key)
                guard range.location != NSNotFound else {
                    signal("[tour] FAIL no \(key)")
                    return false
                }
                let word = text.firstRect(forCharacterRange: range, actualRange: nil)
                await pointer.move(to: CGPoint(x: word.midX, y: word.midY - 3), seconds: 0.9)
                return true
            }
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                guard await rest(on: "difficulty") else { return }
                await pause(2.4)
                let value = place(of: "gamemode=survival")
                guard value.location != NSNotFound else { return signal("[tour] FAIL no gamemode line") }
                let end = NSRange(location: value.upperBound, length: 0)
                let line = text.firstRect(forCharacterRange: end, actualRange: nil)
                await pointer.move(to: CGPoint(x: line.minX + 14, y: line.midY - 3), seconds: 0.9)
                await pointer.click(isTracked: true)
                main.makeFirstResponder(text)
                text.textSelection = end
                guard await waitForCaptureCondition(attempts: 30, { text.isCompletionActive }) else {
                    return signal("[tour] FAIL no suggestions")
                }
                await pause(1.1)
                for _ in 0..<2 {
                    press(key: 125, "\u{F701}", in: main)
                    await pause(0.45)
                }
                await pause(0.5)
                press(key: 36, "\r", in: main)
                await pause(0.8)
                signal(
                    "[capture] film editor \((text.text ?? "").components(separatedBy: "\n").dropFirst(5).first ?? "")")
                guard await rest(on: "view-distance") else { return }
                await pause(2.2)
                await pointer.move(to: CGPoint(x: area.midX + 60, y: area.minY + 120), seconds: 0.8)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        // MARK: Liquid Glass

        /// Goes through the glass of one screen: a switch, a choice in a popover and a search.
        private static func filmLiquidGlass(_ app: AppState, serverID: String, in main: NSWindow) async {
            guard let server = app.servers.first(where: { $0.id == serverID }) else { return }
            let plugins = app.plugins(for: server)
            _ = await waitForCaptureCondition(attempts: 300) { plugins.load == .loaded && !plugins.results.isEmpty }
            await pause(3)
            let area = corner(of: main, width: 860)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 130))
            func press(_ name: String, in window: NSWindow) async -> Bool {
                guard let button = await find(name, in: window, { buttons(name, in: window).first }) else {
                    return false
                }
                await pointer.move(to: button.pressPoint, seconds: 0.7)
                await pause(0.08)
                await pointer.click()
                return true
            }
            func choose(_ source: PluginSource) async -> Bool {
                let name = L10n.t(source.titleKey)
                guard let part = await find(name, in: main, { segment(name, in: main) }) else { return false }
                await pointer.move(to: part.pressPoint, seconds: 0.7)
                await pause(0.08)
                await pointer.click(isTracked: true)
                return true
            }
            func loaded() async {
                guard plugins.load != .loaded else { return }
                await leaveOut { _ = await waitForCaptureCondition(attempts: 100) { plugins.load == .loaded } }
            }
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                guard await choose(.hangar) else { return }
                await pause(0.6)
                await loaded()
                await pause(1)
                guard await choose(.modrinth) else { return }
                await pause(0.6)
                await loaded()
                await pause(0.5)
                guard await press(L10n.t("plugins.browser.sortLabel"), in: main) else { return }
                guard let list = await popover(over: main) else { return }
                await pause(0.7)
                pointer.popover = list
                guard await press(L10n.t(PluginSort.downloads.titleKey), in: list) else { return }
                pointer.popover = nil
                main.looksActive()
                await pause(0.6)
                await loaded()
                await pause(0.4)
                guard let field = elements(.textField, in: main).first else {
                    return signal("[tour] FAIL no search field")
                }
                await pointer.move(to: CGPoint(x: field.minX + 90, y: field.midY), seconds: 0.8)
                await pointer.click()
                await pause(0.2)
                await typeWords("map", in: main, every: 0.14)
                await pause(0.7)
                await loaded()
                await pause(1.4)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        /// Where one part of a system switch is on screen: the parts are not buttons.
        private static func segment(_ name: String, in main: NSWindow) -> CGRect? {
            var queue = [main.contentView?.superview].compactMap { $0 }
            while !queue.isEmpty {
                let view = queue.removeFirst()
                if let control = view as? NSSegmentedControl,
                    let index = (0..<control.segmentCount).first(where: { control.label(forSegment: $0) == name }),
                    let parts = control.cell?.accessibilityChildren(), parts.indices.contains(index)
                {
                    return (parts[index] as? NSAccessibilityProtocol)?.accessibilityFrame()
                }
                queue += view.subviews
            }
            return nil
        }

        // MARK: Toolbar

        /// Drags two buttons onto the toolbar and moves one that is there already.
        private static func filmToolbar(_ files: FilesModel, in main: NSWindow) async {
            await keepingSettings("files.") {
                await pause(1.5)
                files.isCustomizingToolbar = true
                guard let editor = await popover(over: main) else { return }
                await pause(1.5)
                let area = corner(of: main, width: 920)
                let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 150))
                @MainActor func carry(_ id: String, _ symbol: String, _ title: String?, to next: String, before: Bool)
                    async -> Bool
                {
                    let isNew = title != nil
                    guard
                        let start = GlassDebug.slotScreenRect(
                            for: isNew ? "palette.\(id)" : id, in: isNew ? editor : main),
                        let end = GlassDebug.slotScreenRect(for: next, in: main)
                    else {
                        signal("[tour] FAIL no \(id) or \(next)")
                        return false
                    }
                    // Items of the palette have their name below them.
                    await pointer.move(
                        to: CGPoint(x: start.midX, y: isNew ? start.maxY - 20 : start.midY), seconds: 0.7)
                    let picture = GlassBarDragPreview(title: title) { Image(systemName: symbol) }
                        .environment(\.colorScheme, .dark)
                    let isTaken = await pointer.carry(
                        id, picture: picture, over: main,
                        to: CGPoint(x: before ? end.minX + 4 : end.maxX - 4, y: end.midY), seconds: 0.95)
                    if !isTaken { signal("[tour] FAIL \(id) was not dropped") }
                    await pause(0.55)
                    return isTaken
                }
                let isJapanese = L10n.language == "ja"
                await film(area) {
                    pointer.fade(in: true)
                    await pause(0.35)
                    guard
                        await carry(
                            "favorites", "star", isJapanese ? "よく使うフォルダ" : "Favorites", to: "gallery", before: false)
                    else { return }
                    guard
                        await carry(
                            "share", "square.and.arrow.up", isJapanese ? "共有" : "Share", to: "trash", before: true)
                    else { return }
                    guard await carry("favorites", "star", nil, to: "icons", before: true) else { return }
                    await pause(0.3)
                    await pointer.move(to: CGPoint(x: area.midX + 60, y: area.minY + 150), seconds: 0.7)
                    files.isCustomizingToolbar = false
                    await pause(1.8)
                    pointer.fade(in: false)
                    await pause(0.4)
                }
            }
        }

        // MARK: Files

        /// Looks at a world in all four views, then at a picture in Quick Look.
        private static func filmNewFiles(_ files: FilesModel, in main: NSWindow) async {
            let remembered = rememberedFilesViews()
            defer { restoreFilesViews(remembered) }
            await pause(2)
            let area = corner(of: main)
            let pointer = pointer(in: main, at: CGPoint(x: area.midX + 60, y: area.minY + 110))
            func press(_ name: String) async -> Bool {
                guard let button = await find(name, in: main, { buttons(name, in: main).first }) else { return false }
                await pointer.move(to: button.center, seconds: 0.6)
                await pause(0.08)
                await pointer.click()
                return true
            }
            func show(_ mode: FilesViewMode) async -> Bool {
                guard await press(L10n.t("native.files.view.\(mode.rawValue)")) else { return false }
                let isShown = await waitForCaptureCondition(attempts: 20) { files.viewMode == mode }
                if !isShown { signal("[tour] FAIL \(mode.rawValue) was not chosen") }
                return isShown
            }
            func choose(_ name: String) async -> Bool {
                // A tile of the icons is a button, a row of the columns is only its words.
                let place = await find(name, in: main) { (buttons(name, in: main) + texts(name, in: main)).first }
                guard let tile = place else { return false }
                await pointer.move(to: CGPoint(x: tile.midX + 6, y: tile.midY + 6), seconds: 0.75)
                await pointer.click()
                return true
            }
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                guard await choose("world") else { return }
                await pause(0.35)
                guard await show(.list) else { return }
                await pause(0.8)
                guard await show(.gallery) else { return }
                await pause(1.5)
                // All files at once: the picture is there without scrolling.
                guard await show(.columns) else { return }
                await pause(0.4)
                guard await choose("server-icon.png") else { return }
                await pause(0.25)
                let quickLook = L10n.language == "ja" ? "クイックルック" : "Quick Look"
                guard let panel = QLPreviewPanel.shared() else { return signal("[tour] FAIL no Quick Look") }
                panel.collectionBehavior = NSWindow.staysForFilm
                panel.alphaValue = 0
                guard await press(quickLook) else { return }
                guard await waitForCaptureCondition(attempts: 30, { panel.isVisible }) else {
                    return signal("[tour] FAIL Quick Look did not open")
                }
                // It loads for seconds, and takes the picture's size when it is done.
                await leaveOut {
                    await pause(3.5)
                    panel.setFrame(
                        CGRect(x: area.midX - 180, y: area.minY + 46, width: 360, height: 388), display: true)
                    await pause(0.5)
                }
                panel.animator().alphaValue = 1
                await pause(1.9)
                // Closing it brings it back for a moment: it stays open, unseen, until the scene is over.
                panel.animator().alphaValue = 0
                main.looksActive()
                await pointer.move(to: CGPoint(x: area.midX + 60, y: area.minY + 110), seconds: 0.8)
                pointer.fade(in: false)
                await pause(0.4)
            }
            files.toggleQuickLook()
        }
    }
#endif
