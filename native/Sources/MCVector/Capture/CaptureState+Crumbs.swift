// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit

    extension CaptureState {
        /// PLAYGROUND-breadcrumbs-dentdrag: real mouse drags on the breadcrumb
        /// page while capture.sh records. A file is held over a folder (the
        /// folder dents) and dropped, then dragged onto the root crumb (it
        /// swells) and dropped there.
        @MainActor
        static func dragOntoCrumbs(in window: NSWindow, id: String) async {
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            guard AXIsProcessTrustedWithOptions(options) else {
                signal("[capture] accessibility required: \(id)")
                return
            }
            // Let capture.sh start recording first.
            try? await Task.sleep(for: .milliseconds(1500))
            let frames = PlaygroundWindow.segmentedFrames
            guard let file = frames["tile-ops.json"], let folder = frames["tile-world"],
                let crumbs = frames["crumbs"]
            else {
                signal("[capture] breadcrumb sample frames missing: \(id)")
                return
            }
            await drag(
                from: CGPoint(x: file.midX, y: file.midY), to: CGPoint(x: folder.midX, y: folder.midY),
                in: window, label: "file onto folder", id: id)
            try? await Task.sleep(for: .milliseconds(1200))
            // The root crumb sits at the bar's leading edge, after its padding.
            let root = CGPoint(x: crumbs.minX + 34, y: crumbs.midY)
            await drag(
                from: CGPoint(x: file.midX, y: file.midY), to: root, in: window, label: "file onto root crumb",
                id: id)
            GlassDebug.log("capture", "id=\(id) crumb drags done")
        }

        /// One left-button drag between two points in the window's SwiftUI
        /// global space, held over the end for a moment before letting go.
        @MainActor
        private static func drag(from start: CGPoint, to end: CGPoint, in window: NSWindow, label: String, id: String)
            async
        {
            let from = screenPoint(start, in: window)
            let target = screenPoint(end, in: window)
            GlassDebug.log("capture", "id=\(id) event=drag \(label) from=\(from) to=\(target)")
            post(.leftMouseDown, at: from)
            // A short hold and a few small moves start the drag session, as a
            // hand does, then glide over.
            try? await Task.sleep(for: .milliseconds(250))
            for nudge in 1...4 {
                post(.leftMouseDragged, at: CGPoint(x: from.x - CGFloat(nudge) * 2, y: from.y))
                try? await Task.sleep(for: .milliseconds(40))
            }
            for step in 1...20 {
                let progress = CGFloat(step) / 20
                post(
                    .leftMouseDragged,
                    at: CGPoint(x: from.x + (target.x - from.x) * progress, y: from.y + (target.y - from.y) * progress))
                try? await Task.sleep(for: .milliseconds(33))
            }
            // Held over the target: small moves keep the drag session updating.
            for wiggle in 0..<10 {
                post(.leftMouseDragged, at: CGPoint(x: target.x + (wiggle.isMultiple(of: 2) ? 0.5 : -0.5), y: target.y))
                try? await Task.sleep(for: .milliseconds(100))
            }
            GlassDebug.log("capture", "id=\(id) event=drop \(label)")
            post(.leftMouseUp, at: target)
        }

        /// A point in the window's SwiftUI global space (origin at the top left
        /// of the content view) in CGEvent's screen space (origin at the top
        /// left of the primary screen).
        @MainActor
        private static func screenPoint(_ point: CGPoint, in window: NSWindow) -> CGPoint {
            guard let content = window.contentView else { return point }
            let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
            let contentTop = window.frame.minY + content.frame.maxY
            return CGPoint(
                x: window.frame.minX + content.frame.minX + point.x, y: primaryHeight - contentTop + point.y)
        }

        private static func post(_ type: CGEventType, at point: CGPoint) {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
    }
#endif
