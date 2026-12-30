// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// Where things are on a page of the tour. Every page uses the same places, so that the headline
/// and the buttons stay put while the pages change.
struct TourLayout: Equatable {
    /// The size everything is drawn at: 1 on a screen with room for `height`.
    let unit: CGFloat
    let size: CGSize

    /// The room a page takes at full size.
    static let height: CGFloat = 800
    /// The part of the app a loop shows (native/scripts/tour-videos.sh), in the app's own points.
    static let film = CGSize(width: 760, height: 470)
    /// How large the loop is on the page.
    static let hero = CGSize(width: 700, height: 700 * film.height / film.width)
    static let settingsHeight: CGFloat = 116

    init(in size: CGSize) {
        self.size = size
        // Some air above and below, and no larger than needed: the dark around it is part of the picture.
        unit = min(max(min(size.height * 0.92 / Self.height, size.width / 900), 0.6), 1.15)
    }

    /// The first line of the page, so that it sits in the middle.
    var top: CGFloat { max((size.height - Self.height * unit) / 2, 0) }
    var heroSize: CGSize { CGSize(width: Self.hero.width * unit, height: Self.hero.height * unit) }
    var heroCenter: CGPoint { CGPoint(x: size.width / 2, y: top + heroSize.height / 2) }
}
