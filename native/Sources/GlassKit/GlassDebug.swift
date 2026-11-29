// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import QuartzCore

#if DEBUG
    import AppKit
#endif

/// A debug trace of GlassKit's motion (pointer events, the held shape, the
/// limits and the drawn frames), for finding out why glass moves where it
/// does. Off unless the app sets `sink` (debug builds only).
public enum GlassDebug {
    /// Receives each line. Set it once at launch.
    nonisolated(unsafe) public static var sink: ((String) -> Void)?

    #if DEBUG
        @MainActor
        private final class SlotProbeReference {
            weak var view: NSView?

            init(view: NSView) { self.view = view }
        }

        @MainActor private static var slotProbes: [String: [SlotProbeReference]] = [:]
        @MainActor private static var slotRects: [String: [Int: CGRect]] = [:]
    #endif

    public static func log(_ tag: String, _ message: @autoclosure () -> String) {
        guard let sink else { return }
        sink(String(format: "%.3f ", CACurrentMediaTime()) + tag + " " + message())
    }

    public static func rect(_ rect: CGRect) -> String {
        String(format: "x=%.1f…%.1f y=%.1f…%.1f", rect.minX, rect.maxX, rect.minY, rect.maxY)
    }

    #if DEBUG
        /// Tracks toolbar-hosted buttons without assuming the SwiftUI content origin.
        @MainActor
        public static func trackSlotView(_ view: NSView, id: String) {
            guard sink != nil else { return }
            var probes = slotProbes[id, default: []]
            probes.removeAll { $0.view == nil }
            if !probes.contains(where: { $0.view === view }) { probes.append(SlotProbeReference(view: view)) }
            slotProbes[id] = probes
            _ = slotScreenRect(for: id, in: view.window)
        }

        /// Refreshes the frame at lookup time because AppKit can move a toolbar
        /// window without asking its hosted SwiftUI content to lay out again.
        @MainActor
        public static func slotScreenRect(for id: String, in window: NSWindow?) -> CGRect? {
            guard sink != nil, let window else { return nil }
            let probes = slotProbes[id, default: []].filter { $0.view != nil }
            slotProbes[id] = probes
            guard let view = probes.compactMap(\.view).first(where: { $0.window === window }) else { return nil }
            let rect = window.convertToScreen(view.convert(view.bounds, to: nil))
            let windowID = window.windowNumber
            let previous = slotRects[id]?[windowID]
            slotRects[id, default: [:]][windowID] = rect
            if previous != rect {
                log("bar.slot", "id=\(id) window=\(windowID) screen=\(Self.rect(rect))")
            }
            return rect
        }
    #endif
}
