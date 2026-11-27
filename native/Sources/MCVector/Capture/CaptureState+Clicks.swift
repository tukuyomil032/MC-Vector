// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit

    extension CaptureState {
        /// PLAYGROUND-segmented-click: clicks the end segments of both sliding
        /// switches with real mouse events (right end, then left end, three
        /// times), so a recording shows what a real pointer does to the thumb.
        /// Scripted presses do not go through AppKit's mouse handling.
        @MainActor
        static func clickSegmentEnds(in window: NSWindow, id: String) async {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                signal("[capture] accessibility required: \(id)")
                return
            }
            // Let capture.sh start recording first.
            try? await Task.sleep(for: .milliseconds(1500))
            for _ in 0..<3 {
                for key in ["source", "tab"] {
                    guard let frame = PlaygroundWindow.segmentedFrames[key] else { continue }
                    for end in [frame.maxX - 18, frame.minX + 18] {
                        await click(CGPoint(x: end, y: frame.midY), in: window, label: key)
                        try? await Task.sleep(for: .milliseconds(700))
                    }
                }
            }
            GlassDebug.log("capture", "clicks done")
        }

        /// One left click at a point in the window's SwiftUI global space
        /// (origin at the top left of the content view).
        @MainActor
        private static func click(_ point: CGPoint, in window: NSWindow, label: String) async {
            guard let content = window.contentView else { return }
            // CGEvent uses global coordinates with the origin at the top left
            // of the primary screen; AppKit frames start at its bottom left.
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let contentTop = window.frame.minY + content.frame.maxY
            let screen = CGPoint(
                x: window.frame.minX + content.frame.minX + point.x, y: primaryHeight - contentTop + point.y)
            GlassDebug.log(
                "capture",
                String(
                    format: "click %@ at window (%.1f,%.1f) screen (%.1f,%.1f)", label, point.x, point.y,
                    screen.x, screen.y))
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: screen, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            GlassDebug.log("capture", "mouse down")
            try? await Task.sleep(for: .milliseconds(90))
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: screen, mouseButton: .left)?
                .post(tap: .cghidEventTap)
            GlassDebug.log("capture", "mouse up")
        }
    }
#endif
