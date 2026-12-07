// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit

    extension CaptureState {
        /// PLAYGROUND-appMotion-cardclick: a real click opens the server card's
        /// popover, ↓ moves through the servers, then Esc closes it.
        @MainActor
        static func clickServerCard(in window: NSWindow, id: String) async {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                signal("[capture] accessibility required: \(id)")
                return
            }
            try? await Task.sleep(for: .milliseconds(1500))
            guard let card = PlaygroundWindow.segmentedFrames["serverCard"], let content = window.contentView else {
                signal("[capture] server card frame missing: \(id)")
                return
            }
            // The card's label row is its top 56 pt.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let contentTop = window.frame.minY + content.frame.maxY
            let point = CGPoint(
                x: window.frame.minX + content.frame.minX + card.midX, y: primaryHeight - contentTop + card.minY + 28)
            GlassDebug.log("capture", "id=\(id) click card at \(point)")
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                    .post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(90))
            }
            try? await Task.sleep(for: .milliseconds(1400))
            // ↓ (125) moves the highlight, Esc (53) closes the list.
            for key: CGKeyCode in [125, 53] {
                GlassDebug.log("capture", "id=\(id) key \(key)")
                for down in [true, false] {
                    CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: down)?.post(tap: .cghidEventTap)
                }
                try? await Task.sleep(for: .milliseconds(1200))
            }
        }
    }
#endif
