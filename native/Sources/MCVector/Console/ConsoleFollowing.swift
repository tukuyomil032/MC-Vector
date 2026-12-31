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

    /// How far from the end still counts as the end. The scroll view keeps the end in view only
    /// from there (React's 120 px would hide "jump to latest" while new lines run out of view).
    static let reach: CGFloat = 4

    /// After a jump to the end: how often, and how long after each try, to see whether it holds.
    static let landingTries = 6
    static let landingPause = Duration.milliseconds(250)

    static func jumpsAgain(follows: Bool, isPositionedByUser: Bool) -> Bool { !follows && !isPositionedByUser }

    static func follows(_ wasFollowing: Bool, from old: Place, to new: Place) -> Bool {
        if new.distanceToEnd < reach { return true }
        let scrolledUp = new.top < old.top - 0.5 && abs(new.contentHeight - old.contentHeight) < 0.5
        return wasFollowing && !scrolledUp
    }
}
