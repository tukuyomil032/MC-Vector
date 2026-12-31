// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// What the main window's close button and ⌘W do. The questions come while the window is
/// still there: once it is gone, Cancel has nothing to go back to.
@MainActor
enum MainWindowClosing {
    static func install(on window: NSWindow, app: AppState) {
        app.closeWindow = { [weak window] in
            Task {
                // The editor's question is still on the window, and AppKit closes none with a sheet.
                for _ in 0..<100 where window?.attachedSheet != nil { try? await Task.sleep(for: .milliseconds(20)) }
                window?.performClose(nil)
            }
        }
        CloseGuard.install(on: window) { [weak window] in
            // The file editor asks about its unsaved changes, then closes the window itself.
            guard app.mayCloseWindow() else { return false }
            let others = NSApp.windows.filter { $0 !== window && $0.canBecomeMain }
            guard isLast(others: others.map { $0.isVisible || $0.isMiniaturized }) else { return true }
            // Closing the last window quits, and quitting asks about running servers. Not
            // from inside this call: AppKit is still closing the window.
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return false
        }
    }

    /// Whether no other window keeps the app open; `others` says which of them are open.
    nonisolated static func isLast(others: [Bool]) -> Bool { !others.contains(true) }
}
