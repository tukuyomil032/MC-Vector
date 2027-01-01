// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import SwiftUI

    /// Debug-only: writes single UI parts (`PartsCatalog`) to PNG files for release art, then
    /// quits without opening the app's windows. Driven by `native/scripts/parts.sh`:
    ///
    /// - `--list-parts`: reports every part as `[parts] part: <id>\t<group>\t<title>\t<method>`.
    /// - `--render-parts <id,...> --parts-out <dir> [--parts-thread <uuid>]`: writes `<id>.png`.
    ///   `renderer` parts are drawn by ImageRenderer at 3x; `window` and `toolbarWindow` parts
    ///   are shown in a window whose number is reported as `[parts] window: <number> <path>`,
    ///   and the script (which has the Screen Recording grant) captures it to that path.
    ///
    /// Lines go through `CaptureState.signal` (stderr and MCVECTOR_CAPTURE_SIGNAL).
    @MainActor
    enum PartsRenderer {
        static var isRequested: Bool {
            CommandLine.arguments.contains("--list-parts") || CommandLine.arguments.contains("--render-parts")
        }

        private static var isInBackground: Bool {
            BackgroundRun.isRequested(ProcessInfo.processInfo.environment)
        }

        private static func value(after flag: String) -> String? {
            let arguments = CommandLine.arguments
            guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }

        /// Called before SwiftUI's App starts.
        static func runAndExit() -> Never {
            let app = NSApplication.shared
            // A regular app can become active, so windows draw as key (accent-colored buttons).
            if !isInBackground { app.setActivationPolicy(.regular) }
            app.appearance = NSAppearance(named: .darkAqua)
            // Start once launching has finished: activation asked for earlier is dropped.
            let observer = NotificationCenter.default.addObserver(
                forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { startRun() }
            }
            withExtendedLifetime(observer) { app.run() }
            exit(0)
        }

        private static func startRun() {
            Task { @MainActor in
                var succeeded = false
                if #available(macOS 26, *) {
                    succeeded = await run()
                } else {
                    CaptureState.signal("[parts] failed: macOS 26 is required")
                }
                exit(succeeded ? 0 : 1)
            }
        }

        @available(macOS 26, *)
        private static func run() async -> Bool {
            if CommandLine.arguments.contains("--list-parts") {
                for part in PartsCatalog.all {
                    CaptureState.signal(
                        "[parts] part: \(part.id)\t\(part.group)\t\(part.title)\t\(part.method.rawValue)")
                }
                CaptureState.signal("[parts] done")
                return true
            }
            let ids = value(after: "--render-parts")?.split(separator: ",").map(String.init) ?? []
            let directory = URL(
                fileURLWithPath: value(after: "--parts-out") ?? NSTemporaryDirectory(), isDirectory: true)
            let context = PartsContext(threadID: value(after: "--parts-thread").flatMap(UUID.init(uuidString:)))
            NSApp.activate()
            var manifest: [[String: Any]] = []
            var failed = false
            for id in ids {
                do {
                    guard let part = PartsCatalog.part(id) else { throw PartsError.unknownPart(id) }
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                    let url = directory.appendingPathComponent("\(id).png")
                    let view = try await part.make(context)
                    let size = try await render(part, view: view, to: url)
                    manifest.append([
                        "id": id, "method": part.method.rawValue, "width": size.width, "height": size.height,
                        "scale": part.method == .renderer ? 3 : Int(NSScreen.main?.backingScaleFactor ?? 2),
                    ])
                    CaptureState.signal("[parts] wrote: \(id)")
                } catch {
                    failed = true
                    CaptureState.signal("[parts] failed: \(id): \(error)")
                }
            }
            if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            {
                try? data.write(to: directory.appendingPathComponent("parts.json"))
            }
            await context.endSessions()
            CaptureState.signal("[parts] done")
            return !failed
        }

        /// The part as the app shows it: the app's language and dark look, no scroll bars, and
        /// the settings window's background under pages.
        @available(macOS 26, *)
        private static func dressed(_ part: UIPart, _ view: AnyView) -> some View {
            view
                .frame(width: part.width, height: part.height)
                .background {
                    if part.backdrop {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(nsColor: .windowBackgroundColor))
                    }
                }
                .clipShape(.rect(cornerRadius: part.backdrop ? 20 : 0, style: .continuous))
                .scrollIndicators(.never)
                .environment(\.locale, Locale(identifier: L10n.language))
                .environment(\.colorScheme, .dark)
        }

        @available(macOS 26, *)
        private static func render(_ part: UIPart, view: AnyView, to url: URL) async throws -> CGSize {
            let content = AnyView(dressed(part, view))
            switch part.method {
            case .renderer:
                let renderer = ImageRenderer(content: content)
                renderer.scale = 3
                renderer.isOpaque = false
                guard let image = renderer.cgImage else { throw PartsError.noImage }
                let rep = NSBitmapImageRep(cgImage: image)
                guard let data = rep.representation(using: .png, properties: [:]) else { throw PartsError.noImage }
                try data.write(to: url)
                return CGSize(width: image.width / 3, height: image.height / 3)
            case .window:
                let host = NSHostingView(rootView: content)
                return try await capture(window: partWindow(size: host.fittingSize, content: host), to: url)
            case .toolbarWindow:
                return try await capture(
                    window: toolbarWindow(width: part.width, content: content), to: url, drag: part.drag)
            case .popover:
                let host = NSHostingView(rootView: content)
                defer {
                    CaptureRun.opensModelPopover = false
                    CaptureRun.opensModelList = false
                }
                return try await capture(
                    window: partWindow(size: host.fittingSize, content: host), to: url, popover: true)
            case .alert:
                guard let alert = part.alert?() else { throw PartsError.noImage }
                // `screencapture -l` of an alert's own window is see-through, but a window's picture
                // includes its sheet: the alert is shown over a plain window, to be cut out later.
                let side = part.width + 160
                let parent = partWindow(size: CGSize(width: side, height: side), content: NSView())
                parent.isOpaque = true
                parent.backgroundColor = .windowBackgroundColor
                parent.makeKeyAndOrderFront(nil)
                alert.beginSheetModal(for: parent, completionHandler: nil)
                defer { parent.endSheet(alert.window) }
                return try await capture(window: parent, to: url)
            }
        }

        private static func partWindow(size: CGSize, content: NSView) -> NSWindow {
            let window = KeyWindow(
                contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered,
                defer: false)
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.contentView = content
            return window
        }

        /// A window that is only its toolbar, so items that are glass only inside a toolbar
        /// (the system segmented control) draw as they do in the app.
        private static func toolbarWindow(width: CGFloat, content: AnyView) -> NSWindow {
            let controller = NSHostingController(rootView: content)
            controller.sceneBridgingOptions = [.toolbars]
            // The content is empty; the window keeps the width given here instead of shrinking to it.
            controller.sizingOptions = []
            let window = KeyWindow(
                contentRect: CGRect(x: 0, y: 0, width: width, height: 56),
                styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.contentViewController = controller
            // Only the toolbar's glass items show; the window itself is see-through.
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.toolbarStyle = .unified
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                window.standardWindowButton(button)?.isHidden = true
            }
            window.setContentSize(CGSize(width: width, height: 56))
            return window
        }

        @available(macOS 26, *)
        private static func capture(
            window: NSWindow, to url: URL, drag: ToolbarDrag? = nil, popover: Bool = false
        ) async throws -> CGSize {
            window.appearance = NSAppearance(named: .darkAqua)
            if isInBackground {
                window.ignoresMouseEvents = true
            } else {
                window.level = .floating
            }
            if let screen = NSScreen.main?.visibleFrame {
                window.setFrameTopLeftPoint(CGPoint(x: screen.minX + 40, y: screen.maxY - 40))
            }
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            // Let async images (plugin icons), glass and layout settle, and the activation land.
            for _ in 0..<15 {
                try? await Task.sleep(for: .milliseconds(100))
                if NSApp.isActive { break }
                NSApp.activate()
            }
            // Approval cards fade in when the window becomes key; a second was too short for them.
            let settle = Int(ProcessInfo.processInfo.environment["PARTS_SETTLE_MS"] ?? "") ?? 3000
            try? await Task.sleep(for: .milliseconds(settle))
            CaptureState.signal(
                "[parts] state: active=\(NSApp.isActive) key=\(window.isKeyWindow) size=\(window.frame.size)"
                    + " toolbarItems=\(window.toolbar?.items.count ?? -1)")
            try? FileManager.default.removeItem(at: url)
            var release: CGPoint?
            if let drag {
                // The lens is drawn in its own overlay window and reaches past the switch, so a
                // dragged part is captured as a screen region over an opaque window background,
                // inset from the window's rounded corners. It shows only while the pointer moves,
                // so a few frames are taken (<id>-frame<n>.png) and the first is <id>.png.
                window.isOpaque = true
                window.backgroundColor = .windowBackgroundColor
                release = try await pressAndDrag(segmentedIn: window, drag: drag)
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                let inset: CGFloat = 14
                let frame = window.frame.insetBy(dx: inset, dy: 2)
                // Where the switches part, in points from the region's left edge: two drags (one
                // per switch) can be joined there into one picture.
                let switches = segmentedControls(in: window).map { $0.convert($0.bounds, to: nil) }
                if switches.count > 1 {
                    CaptureState.signal("[parts] seam: \((switches[0].maxX + switches[1].minX) / 2 - inset)")
                }
                let rect =
                    "\(Int(frame.minX)),\(Int(primaryHeight - frame.maxY)),\(Int(frame.width)),\(Int(frame.height))"
                let base = url.deletingPathExtension().path
                for index in 1...4 {
                    let frameURL = URL(fileURLWithPath: "\(base)-frame\(index).png")
                    try? FileManager.default.removeItem(at: frameURL)
                    CaptureState.signal("[parts] region: \(rect) \(frameURL.path)")
                    await waitForFile(frameURL, wiggling: release)
                }
                try? FileManager.default.copyItem(at: URL(fileURLWithPath: "\(base)-frame1.png"), to: url)
            } else if popover {
                // A popover is its own window above the part's.
                guard
                    let shown = NSApp.windows.first(where: {
                        $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover")
                    })
                else { throw PartsError.noPopover }
                CaptureState.signal("[parts] window: \(shown.windowNumber) \(url.path)")
                await waitForFile(url, wiggling: nil)
            } else {
                CaptureState.signal("[parts] window: \(window.windowNumber) \(url.path)")
                await waitForFile(url, wiggling: nil)
            }
            if let release {
                CGEvent(
                    mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: release, mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(300))
            }
            let size = window.frame.size
            window.orderOut(nil)
            guard FileManager.default.fileExists(atPath: url.path) else { throw PartsError.captureTimedOut }
            return size
        }

        /// Waits (up to 15 s) for the script to write `url`. With `wiggling`, keeps the held pointer
        /// moving a few points around there meanwhile, so a dragged switch's lens stays stretched.
        private static func waitForFile(_ url: URL, wiggling point: CGPoint?) async {
            var waited = 0
            while !FileManager.default.fileExists(atPath: url.path), waited < 500 {
                if let point {
                    let nudge = CGPoint(x: point.x + (waited.isMultiple(of: 2) ? 6 : -6), y: point.y)
                    CGEvent(
                        mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: nudge,
                        mouseButton: .left)?
                        .post(tap: .cghidEventTap)
                }
                try? await Task.sleep(for: .milliseconds(30))
                waited += 1
            }
        }

        /// Presses the middle of a toolbar switch's first segment and drags `drag.fraction` of the
        /// way to the second, with real mouse events (as CaptureState+Clicks does), then holds.
        /// Returns where to release, in CGEvent coordinates.
        @available(macOS 26, *)
        private static func pressAndDrag(segmentedIn window: NSWindow, drag: ToolbarDrag) async throws -> CGPoint {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else { throw PartsError.accessibilityRequired }
            // Real events land on whatever is under the pointer: only press when this window is in front.
            guard NSApp.isActive, window.isKeyWindow else { throw PartsError.notInFront }
            let controls = segmentedControls(in: window)
            guard drag.control < controls.count, controls[drag.control].segmentCount > 1 else {
                throw PartsError.noSegmentedControl
            }
            let control = controls[drag.control]
            let fraction = drag.fraction
            let bounds = control.bounds
            let segmentWidth = bounds.width / CGFloat(control.segmentCount)
            func screenPoint(offset: CGFloat) -> CGPoint {
                let inWindow = control.convert(CGPoint(x: offset, y: bounds.midY), to: nil)
                let onScreen = window.convertPoint(toScreen: inWindow)
                // CGEvent's origin is the primary screen's top left; AppKit's is its bottom left.
                let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
                return CGPoint(x: onScreen.x, y: primaryHeight - onScreen.y)
            }
            let start = screenPoint(offset: segmentWidth / 2)
            let end = screenPoint(offset: segmentWidth / 2 + segmentWidth * fraction)
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(150))
            for step in 1...12 {
                let progress = CGFloat(step) / 12
                let point = CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y)
                CGEvent(
                    mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: point,
                    mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(33))
            }
            return end
        }

        /// The window's segmented controls (its toolbar switches), left to right.
        private static func segmentedControls(in window: NSWindow) -> [NSSegmentedControl] {
            guard let frame = window.contentView?.superview else { return [] }
            return allSegmented(in: frame).sorted { lhs, rhs in
                lhs.convert(lhs.bounds, to: nil).minX < rhs.convert(rhs.bounds, to: nil).minX
            }
        }

        private static func allSegmented(in view: NSView) -> [NSSegmentedControl] {
            ((view as? NSSegmentedControl).map { [$0] } ?? []) + view.subviews.flatMap(allSegmented(in:))
        }

        /// A borderless window that can become key (borderless windows cannot by default).
        private final class KeyWindow: NSWindow {
            override var canBecomeKey: Bool { true }
            override var canBecomeMain: Bool { true }
        }
    }
#endif
