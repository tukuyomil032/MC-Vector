// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import QuartzCore

/// A debug trace of GlassKit's motion (pointer events, the held shape, the
/// limits and the drawn frames), for finding out why glass moves where it
/// does. Off unless the app sets `sink` (debug builds only).
public enum GlassDebug {
    /// Receives each line. Set it once at launch.
    nonisolated(unsafe) public static var sink: ((String) -> Void)?

    public static func log(_ tag: String, _ message: @autoclosure () -> String) {
        guard let sink else { return }
        sink(String(format: "%.3f ", CACurrentMediaTime()) + tag + " " + message())
    }

    public static func rect(_ rect: CGRect) -> String {
        String(format: "x=%.1f…%.1f y=%.1f…%.1f", rect.minX, rect.maxX, rect.minY, rect.maxY)
    }
}
