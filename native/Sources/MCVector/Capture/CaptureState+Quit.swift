// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import MCVectorCore

    extension CaptureState {
        /// Closes the main window the way its red button does, with a running server or an open
        /// tunnel. e2e.sh then checks that the app is gone and left no process behind.
        static func verifyQuit(_ id: String, app: AppState, runtime: ServerRuntime) async {
            if id == "VERIFY-quit-tunnel" {
                await startStandInTunnel()
                let url = await CoreClient.ngrokSnapshot().url
                check("quit: the tunnel is open", url != nil)
            } else {
                await startStandIn(runtime: runtime, serverID: "server-1")
                check("quit: the server runs", !runtime.activeServerIDs.isEmpty)
            }
            let quit = L10n.t("server.exit.confirm")
            // The question runs its own loop, which only a timer in all modes reaches.
            let press = Timer(timeInterval: 0.3, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard let alert = NSApp.modalWindow, let content = alert.contentView else { return }
                    button(in: content, titled: quit)?.performClick(nil)
                }
            }
            RunLoop.main.add(press, forMode: .common)
            RunLoop.main.add(press, forMode: .modalPanel)
            let close = Timer(timeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    NSApp.windows.first { $0.isVisible && $0.canBecomeMain }?.performClose(nil)
                }
            }
            RunLoop.main.add(close, forMode: .common)
        }

        private static func button(in view: NSView, titled title: String) -> NSButton? {
            if let button = view as? NSButton, button.title == title { return button }
            for subview in view.subviews {
                if let found = button(in: subview, titled: title) { return found }
            }
            return nil
        }
    }
#endif
