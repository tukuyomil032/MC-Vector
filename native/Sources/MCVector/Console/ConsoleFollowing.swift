// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Whether the console stays at the newest line. Only scrolling up ends that: a burst of lines
/// also puts the end far below the visible part, before the view has caught up.
enum ConsoleFollowing {
    struct Place: Equatable {
        var contentHeight: CGFloat
        /// The top and bottom edges of the visible part, in the content.
        var top: CGFloat
        var bottom: CGFloat

        var distanceToEnd: CGFloat { contentHeight - bottom }
    }

    /// React pauses auto-scroll more than 120 px above the bottom.
    static let reach: CGFloat = 120

    static func follows(_ wasFollowing: Bool, from old: Place, to new: Place) -> Bool {
        if new.distanceToEnd < reach { return true }
        let scrolledUp = new.top < old.top - 0.5 && abs(new.contentHeight - old.contentHeight) < 0.5
        return wasFollowing && !scrolledUp
    }
}
