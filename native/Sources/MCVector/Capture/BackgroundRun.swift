// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit

    /// Runs the E2E checks behind the app someone is working in
    /// (`MCVECTOR_BACKGROUND=1`, set by `scripts/e2e.sh`): this app never comes
    /// to the front, but its windows act as if it had, since AppKit keeps the
    /// first click on a background window from some buttons.
    @MainActor
    enum BackgroundRun {
        nonisolated static func isRequested(_ environment: [String: String]) -> Bool {
            environment["MCVECTOR_BACKGROUND"] == "1"
        }

        /// A plain screenshot needs no mouse, and a click on its window would bring
        /// this app to the front. States that click for themselves keep the mouse.
        nonisolated static func ignoresMouse(_ arguments: [String]) -> Bool {
            guard let flag = arguments.firstIndex(of: "--capture-state"), flag + 1 < arguments.count else {
                return false
            }
            let id = arguments[flag + 1]
            return !["VERIFY-", "E2E-", "MOTION-", "PLAYGROUND-"].contains(where: id.hasPrefix)
                && id != "BACKUPS-context-menu"
        }

        /// Call before the app starts.
        static func start() {
            let ignore: @convention(block) (NSApplication) -> Void = { _ in }
            let ignoreFlag: @convention(block) (NSApplication, Bool) -> Void = { _, _ in }
            let yes: @convention(block) (NSObject) -> Bool = { _ in true }
            let isFront: @convention(block) (NSWindow) -> Bool = { $0.isVisible && $0.attachedSheet == nil }
            // Without a Dock icon, macOS does not pick this app when the one in front quits or hides.
            NotificationCenter.default.addObserver(
                forName: NSApplication.willFinishLaunchingNotification, object: nil, queue: nil
            ) { _ in MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.accessory) } }
            if ignoresMouse(CommandLine.arguments) {
                NotificationCenter.default.addObserver(
                    forName: NSWindow.didUpdateNotification, object: nil, queue: nil
                ) { note in
                    let window = note.object as? NSWindow
                    MainActor.assumeIsolated { window?.ignoresMouseEvents = true }
                }
            }
            replace("activate", of: NSApplication.self, with: ignore)
            replace("activateIgnoringOtherApps:", of: NSApplication.self, with: ignoreFlag)
            replace("isActive", of: NSApplication.self, with: yes)
            replace("isKeyWindow", of: NSWindow.self, with: isFront)
        }

        private static func replace(_ selector: String, of type: AnyClass, with block: Any) {
            guard let method = class_getInstanceMethod(type, NSSelectorFromString(selector)) else {
                fatalError("AppKit has no \(type).\(selector)")
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }
#endif
