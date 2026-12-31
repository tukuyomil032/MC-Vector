// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import FilesKit
    import MCVectorCore
    import SwiftUI

    /// The scenes that `scripts/tour-videos.sh` records for the welcome tour: the app's real
    /// screens at work on a throwaway server, and a drawn pointer that really clicks.
    extension CaptureState {
        /// The welcome tour's loops, and the ones of the new features.
        static func isFilm(_ id: String) -> Bool { id.hasPrefix("TOURFILM-") || id.hasPrefix("NEWFILM-") }

        static func showFilm(_ id: String, app: AppState, runtime: ServerRuntime, assistant: AssistantPresentation)
            async
        {
            NSApp.activate()
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }),
                let server = app.servers.first
            else { return }
            main.makeKeyAndOrderFront(nil)
            // The script waits for this before it starts to record.
            defer { signal("[capture] ready: \(id)") }
            NSApp.appearance = NSAppearance(named: .darkAqua)
            // The app as it comes, whatever this Mac's own settings are. Nothing is saved.
            UserDefaults.standard.setVolatileDomain(
                [
                    PluginsHeaderLayout.storageKey: PluginsHeaderLayout.fallback.rawValue,
                    PluginsPaging.storageKey: PluginsPaging.infinite.rawValue,
                    BackupsLayout.storageKey: BackupsLayout.cards.rawValue, "AppleShowScrollBars": "WhenScrolling",
                    FilesPreferences().showsHiddenKey: false,
                    "files.toolbar.layout": filesToolbar(of: id),
                    // Without it the window takes on the wallpaper's color.
                    "AppleReduceDesktopTinting": true,
                ].merging(UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)) { film, _ in film
                },
                forName: UserDefaults.argumentDomain)
            buildAccessibilityTree()
            leaveOutScrollBars()
            switch id {
            case "TOURFILM-plugins":
                resizeMainWindow(to: CGSize(width: 980, height: 640))
                app.navigate(to: .plugins)
                Task { await filmPlugins(app.plugins(for: server), in: main) }
            case "TOURFILM-server":
                // Wide enough for the cards side by side, with the charts below them.
                resizeMainWindow(to: CGSize(width: 1000, height: 618))
                app.navigate(to: .dashboard)
                Task { await filmServer(server.id, app: app, runtime: runtime, in: main) }
            case "TOURFILM-files":
                resizeMainWindow(to: CGSize(width: 980, height: 520))
                FilesView.capturePreset = .init(viewMode: .list)
                app.navigate(to: .files)
                Task { await filmFiles(app.files(for: server.id).model, in: main) }
            case "TOURFILM-editor":
                resizeMainWindow(to: CGSize(width: 980, height: 520))
                FilesView.capturePreset = .init(openFile: "server.properties")
                app.navigate(to: .files)
                Task { await filmEditor(in: main) }
            case "TOURFILM-backups":
                resizeMainWindow(to: CGSize(width: 980, height: 520))
                Task { await filmBackups(server.id, app: app, in: main) }
            case "TOURFILM-assistant":
                resizeMainWindow(to: CGSize(width: 1145, height: 572))
                FilesView.capturePreset = .init(path: ["plugins"], viewMode: .icons)
                app.navigate(to: .files)
                assistant.isOpen = true
                Task { await filmAssistant(server.id, app: app, assistant: assistant, in: main) }
            default:
                if !showWhatsNewFilm(id, app: app, assistant: assistant, in: main, server: server.id) {
                    signal("[capture] unknown film: \(id)")
                }
            }
        }

        /// The view buttons stay side by side at this width with fewer buttons next to them.
        private static func filesToolbar(of id: String) -> [String] {
            let views = ["icons", "list", "columns", "gallery"]
            // The window of the new features covers the upper corners: the buttons are in the middle.
            if id == "NEWFILM-toolbar" { return ["flex"] + views + ["space-1", "new", "space-2", "trash"] }
            if id.hasPrefix("NEWFILM-") { return ["flex"] + views + ["space-1", "quicklook", "info"] }
            return ["back", "forward", "flex"] + views + ["space-1", "new", "space-2", "finder"]
        }

        /// Searches Modrinth for WorldEdit and installs it into the throwaway server, for real.
        private static func filmPlugins(_ plugins: PluginsModel, in main: NSWindow) async {
            _ = await waitForCaptureCondition(attempts: 300) { plugins.load == .loaded && !plugins.results.isEmpty }
            // The icons come after the results.
            await pause(3)
            guard let content = main.contentLayoutArea, let field = elements(.textField, in: main).first else {
                signal("[tour] FAIL no search field")
                return
            }
            // Only the browser, in the shape the tour shows it: no sidebar and no toolbar.
            let area = CGRect(
                x: content.maxX - TourLayout.film.width, y: content.maxY - TourLayout.film.height,
                width: TourLayout.film.width, height: TourLayout.film.height)
            signal("[capture] film window=\(main.frame) content=\(content) field=\(field)")
            main.collectionBehavior = NSWindow.staysForFilm
            main.looksActive()
            let pointer = FilmPointer(over: main, at: CGPoint(x: area.midX + 120, y: area.minY + 90))
            await film(area) {
                pointer.fade(in: true)
                await pause(0.35)
                await pointer.move(to: CGPoint(x: field.minX + 90, y: field.midY), seconds: 0.85)
                await pointer.click()
                await pause(0.25)
                for letter in "world" {
                    (main.firstResponder as? NSTextView)?.insertText(
                        String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                    await pause(0.12)
                }
                let found = await waitForCaptureCondition(attempts: 100) {
                    plugins.load == .loaded
                        && plugins.results.prefix(2).map(\.record.name) == ["WorldEdit", "WorldGuard"]
                }
                guard found else { return signal("[tour] FAIL WorldEdit is not the first result") }
                await pause(1.2)
                let install = L10n.t("plugins.install.button")
                guard let button = buttons(install, in: main).first else { return signal("[tour] FAIL no install") }
                await pointer.move(to: button.pressPoint, seconds: 0.8)
                await pause(0.1)
                await pointer.click()
                _ = await waitForCaptureCondition(attempts: 100) { main.attachedSheet != nil }
                main.attachedSheet?.collectionBehavior = NSWindow.staysForFilm
                await pause(0.75)
                let confirm = L10n.t("plugins.browser.installPlanConfirmButton")
                guard let sheet = main.attachedSheet, let button = buttons(confirm, in: sheet).first else {
                    return signal("[tour] FAIL no confirm")
                }
                await pointer.move(to: button.pressPoint, seconds: 0.7)
                await pause(0.1)
                await pointer.click()
                _ = await waitForCaptureCondition { main.attachedSheet == nil }
                main.looksActive()
                let installed = await waitForCaptureCondition(attempts: 200) {
                    plugins.installing.isEmpty
                        && plugins.installed.contains { $0.plugin.fileName.hasPrefix("worldedit") }
                }
                guard installed else { return signal("[tour] FAIL WorldEdit was not installed") }
                await pause(0.7)
                await pointer.move(to: CGPoint(x: area.midX + 120, y: area.minY + 90), seconds: 0.9)
                await pause(0.5)
                pointer.fade(in: false)
                await pause(0.4)
            }
        }

        /// Runs a scene between the marks the recorder cuts at (scripts/lib/tour-record.swift).
        static func film(_ area: CGRect, scene: () async -> Void) async {
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            let values = [area.minX, top - area.maxY, area.width, area.height].map { String(Int($0.rounded())) }
            signal("[tour] area \(values.joined(separator: ","))")
            guard let path = ProcessInfo.processInfo.environment["MCVECTOR_CAPTURE_SIGNAL"] else { return }
            let recording = await waitForCaptureCondition(attempts: 300) {
                (try? String(contentsOfFile: path, encoding: .utf8))?.contains("[tour] recording") == true
            }
            guard recording else { return signal("[tour] FAIL nobody records") }
            await pause(0.3)
            signal("[tour] begin \(CACurrentMediaTime())")
            await scene()
            signal("[tour] end \(CACurrentMediaTime())")
        }

        /// A wait inside a scene that the clip skips. Nothing should move during it.
        static func leaveOut(_ wait: () async -> Void) async {
            signal("[tour] cut \(CACurrentMediaTime())")
            await wait()
            signal("[tour] resume \(CACurrentMediaTime())")
        }

        /// The top right of the window, toolbar included, in the shape the tour shows loops in.
        static func corner(of main: NSWindow, width: CGFloat = TourLayout.film.width) -> CGRect {
            let height = (width * TourLayout.film.height / TourLayout.film.width).rounded()
            return CGRect(x: main.frame.maxX - width, y: main.frame.maxY - height, width: width, height: height)
        }

        /// Gets the window ready for a recording and puts the pointer in the picture.
        static func pointer(in main: NSWindow, at start: CGPoint) -> FilmPointer {
            main.collectionBehavior = NSWindow.staysForFilm
            main.looksActive()
            return FilmPointer(over: main, at: start)
        }

        /// Types into whatever has the keyboard, one letter at a time.
        static func typeWords(_ text: String, in main: NSWindow, every seconds: Double = 0.1) async {
            for letter in text {
                (main.firstResponder as? NSTextInputClient)?.insertText(
                    String(letter), replacementRange: NSRange(location: NSNotFound, length: 0))
                await pause(seconds)
            }
        }

        static func press(key: UInt16, _ characters: String, in window: NSWindow) {
            for kind in [NSEvent.EventType.keyDown, .keyUp] {
                guard
                    let event = NSEvent.keyEvent(
                        with: kind, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: characters,
                        charactersIgnoringModifiers: characters, isARepeat: false, keyCode: key)
                else { continue }
                NSApp.sendEvent(event)
            }
        }

        /// New results show their scroll bar for a moment, which is only noise in a small loop.
        private static func leaveOutScrollBars() {
            guard
                let method = class_getInstanceMethod(
                    NSScrollView.self, #selector(setter: NSScrollView.hasVerticalScroller))
            else { return }
            let nothing: @convention(block) (NSScrollView, Bool) -> Void = { _, _ in }
            method_setImplementation(method, imp_implementationWithBlock(nothing))
        }

        static func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    }

    extension NSWindow {
        /// Someone may be using the Mac during a recording: Mission Control and other Spaces
        /// must not move the windows.
        static let staysForFilm: CollectionBehavior = [.canJoinAllSpaces, .stationary]

        /// Buttons are gray in a window that is not in front; the recording runs behind.
        func looksActive() {
            becomeMain()
            becomeKey()
        }

        /// The part below the toolbar, in screen coordinates.
        fileprivate var contentLayoutArea: CGRect? { convertToScreen(contentLayoutRect) }
    }

    extension CGRect {
        /// Right and below the middle, so that the arrow does not hide the button's name.
        var pressPoint: CGPoint { CGPoint(x: midX + width * 0.18, y: midY - height * 0.12) }
    }
#endif
