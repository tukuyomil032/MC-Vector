// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import AppKit
    import MCVectorCore
    import SwiftUI

    /// Presses buttons with mouse events at their place on screen. The other
    /// states call the actions directly, so a button that takes no clicks
    /// passes them.
    extension CaptureState {
        static func verifyButtonClicks(_ id: String, app: AppState, feedback: FeedbackCenter) async {
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                check("main window", false, "none")
                return
            }
            buildAccessibilityTree()
            if id == "VERIFY-clicks-plugins" {
                await verifyInstallClick(app: app, in: main)
                return
            }

            app.navigate(to: .console)
            await click(L10n.t("nav.addServer"), in: main, opens: { app.activeSheet == .addServerChoice })
            app.activeSheet = nil
            _ = await waitForCaptureCondition { main.attachedSheet == nil }

            await click(
                L10n.t("console.actions.find"), in: main,
                opens: { button(L10n.t("console.search.regex"), in: main) != nil })
            await click(
                L10n.t("common.close"), in: main,
                opens: { button(L10n.t("console.search.regex"), in: main) == nil })
            // No log lines yet: a toast says so instead of the save panel.
            await click(
                L10n.t("console.actions.saveLogs"), in: main,
                opens: { feedback.toast?.title == L10n.t("console.toast.noLogsToSave") })

            await makeSampleBackups(serverID: "server-1")
            app.navigate(to: .backups)
            for title in [
                BackupsView.createTitle, L10n.t("backups.actions.restore"), L10n.t("backups.actions.tag"),
                L10n.t("common.delete"),
            ] {
                await click(title, in: main, opens: { main.attachedSheet != nil || feedback.modal != nil })
                feedback.finishConfirm(false)
                await pressEscape(onSheetOf: main)
            }
            await verifyUnnamedBackup(in: main)

            // Nothing typed: Add puts the caret in its field.
            app.navigate(to: .users)
            await click(
                L10n.t("users.actions.add"), in: main,
                opens: { (main.firstResponder as? NSTextView)?.isFieldEditor == true })

            ProxyView.capturePreset = .selectAll
            app.navigate(to: .proxy)
            await click(L10n.t("proxySetup.buildNetwork"), in: main, opens: { feedback.modal != nil })
            feedback.finishConfirm(false)
            _ = await waitForCaptureCondition { main.attachedSheet == nil }
            await click(L10n.t("proxySetup.viewHelp"), in: main, opens: { app.route == .proxyHelp })
        }

        /// A backup made with the name field left empty gets the name the sheet shows.
        private static func verifyUnnamedBackup(in main: NSWindow) async {
            let before = Set(((try? await CoreClient.backups(serverID: "server-1")) ?? []).map(\.name))
            await click(BackupsView.createTitle, in: main, opens: { main.attachedSheet != nil })
            guard let sheet = main.attachedSheet else { return }
            var shown: [String] = []
            _ = elements(.staticText, in: sheet) { element in
                shown += ["Value", "Label"].compactMap { accessibility($0, of: element) as? String }
                return false
            }
            await click(L10n.t("common.create"), in: sheet, opens: { main.attachedSheet == nil })
            var made: Set<String> = []
            for _ in 0..<50 where made.isEmpty {
                try? await Task.sleep(for: .milliseconds(100))
                let now = (try? await CoreClient.backups(serverID: "server-1")) ?? []
                made = Set(now.map(\.name)).subtracting(before)
            }
            let help = made.map { L10n.t("backups.modal.fileNameHelp", ["default": $0]) }
            check(
                "the backup has the shown name", help.count == 1 && shown.contains(help[0]),
                "shown=\(shown) made=\(made)")
        }

        /// The Install button on the first card of a real search.
        private static func verifyInstallClick(app: AppState, in main: NSWindow) async {
            PluginsView.capturePreset = .init(tab: .browse, selectFirst: false, installFirst: false)
            app.navigate(to: .plugins)
            let title = L10n.t("plugins.install.button")
            _ = await waitForCaptureCondition(attempts: 150) { button(title, in: main) != nil }
            let before = buttons(title, in: main).count
            // A card being installed shows its progress in place of the button.
            await click(
                title, in: main, opens: { buttons(title, in: main).count < before || main.attachedSheet != nil })
        }

        /// Closes a sheet the way a person does. Ending it from AppKit leaves
        /// SwiftUI's state open, and the sheet comes straight back.
        private static func pressEscape(onSheetOf window: NSWindow) async {
            if let sheet = window.attachedSheet,
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: sheet.windowNumber, context: nil, characters: "\u{1B}",
                    charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)
            {
                NSApp.sendEvent(event)
            }
            _ = await waitForCaptureCondition { window.attachedSheet == nil }
        }

        /// Clicks the button called `title` once and checks what it opens.
        static func click(_ title: String, in window: NSWindow, opens: () -> Bool) async {
            guard await waitForCaptureCondition({ button(title, in: window) != nil }) else {
                check("click \(title)", false, "button not found")
                return
            }
            // Lets the screen's entrance finish, so the button is where it will be clicked.
            try? await Task.sleep(for: .milliseconds(600))
            guard let frame = button(title, in: window) else {
                check("click \(title)", false, "button went away")
                return
            }
            check("not yet open: \(title)", !opens(), "already open before the click")
            await press(at: frame, in: window)
            check("click \(title)", await waitForCaptureCondition(opens), "nothing opened, frame=\(frame)")
        }

        /// Presses the middle of a place on screen. An AppKit switch may not return from the press
        /// until it has the release: `isTracked` puts that in the queue first.
        static func press(at frame: CGRect, in window: NSWindow, isTracked: Bool = false) async {
            let point = window.convertPoint(fromScreen: NSPoint(x: frame.midX, y: frame.midY))
            // Sent to the window, not posted to the system: needs no permission on CI.
            let event = { (type: NSEvent.EventType) in
                NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }
            guard let down = event(.leftMouseDown), let release = event(.leftMouseUp) else { return }
            if isTracked { NSApp.postEvent(release, atStart: false) }
            window.sendEvent(down)
            try? await Task.sleep(for: .milliseconds(90))
            if !isTracked { window.sendEvent(release) }
            try? await Task.sleep(for: .milliseconds(90))
        }

        private static func button(_ title: String, in window: NSWindow) -> CGRect? {
            buttons(title, in: window).first
        }

        /// SwiftUI builds its accessibility tree only once an assistive app asks; CI has none.
        static func buildAccessibilityTree() {
            NSApp.perform(
                NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber,
                with: "AXEnhancedUserInterface")
        }

        /// Screen frames of the enabled buttons called `title` in the window's accessibility tree.
        static func buttons(_ title: String, in window: NSWindow) -> [CGRect] {
            elements(.button, in: window) { element in
                accessibility("Enabled", of: element, getter: "isAccessibilityEnabled") as? Bool != false
                    && ["Label", "Title"].contains { accessibility($0, of: element) as? String == title }
            }
        }

        /// The same for buttons whose name goes on after `title`, with a hint.
        static func buttons(startingWith title: String, in window: NSWindow) -> [CGRect] {
            elements(.button, in: window) { element in
                ["Label", "Title"].contains {
                    (accessibility($0, of: element) as? String)?.hasPrefix(title) == true
                }
            }
        }

        /// Whether `text` is a heading in the window's accessibility tree.
        static func showsHeading(_ text: String, in window: NSWindow) -> Bool {
            !elements(NSAccessibility.Role(rawValue: "AXHeading"), in: window) { element in
                ["Value", "Label", "Title"].contains { accessibility($0, of: element) as? String == text }
            }.isEmpty
        }

        /// Screen frames of the words `text` in the window's accessibility tree.
        static func texts(_ text: String, in window: NSWindow) -> [CGRect] {
            elements(.staticText, in: window) { element in
                ["Value", "Label"].contains { accessibility($0, of: element) as? String == text }
            }
        }

        /// The roles and names in a window, for a scene that did not find what it looks for.
        static func describeElements(of window: NSWindow) -> String {
            var lines: [String] = []
            _ = elements(.button, in: window) { element in
                lines.append("button \(["Label", "Title"].map { accessibility($0, of: element) as? String ?? "-" })")
                return false
            }
            _ = elements(.staticText, in: window) { element in
                lines.append("text \(["Value", "Label"].map { accessibility($0, of: element) as? String ?? "-" })")
                return false
            }
            return lines.joined(separator: "; ")
        }

        /// Screen frames of the elements with this role in the window's accessibility tree.
        static func elements(
            _ role: NSAccessibility.Role, in window: NSWindow, where matches: (NSObject) -> Bool = { _ in true }
        ) -> [CGRect] {
            var found: [CGRect] = []
            var queue: [NSObject] = [window]
            while !queue.isEmpty {
                let element = queue.removeFirst()
                if accessibility("Role", of: element) as? String == role.rawValue, matches(element),
                    let frame = (accessibility("Frame", of: element) as? NSValue)?.rectValue
                {
                    found.append(frame)
                }
                queue += (accessibility("Children", of: element) as? [Any] ?? []).compactMap { $0 as? NSObject }
            }
            return found
        }

        /// SwiftUI's accessibility nodes answer NSAccessibility's methods
        /// without conforming to its protocol in Swift, so they are asked by name.
        private static func accessibility(_ name: String, of element: NSObject, getter: String? = nil) -> Any? {
            let key = "accessibility" + name
            guard element.responds(to: NSSelectorFromString(getter ?? key)) else { return nil }
            return element.value(forKey: key)
        }
    }
#endif
