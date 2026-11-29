// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// How far a held piece of glass reaches past its resting frame, and where its
/// contents go, in points. The glass grows by these insets behind contents
/// that keep their layout, so the contents stay on the glass's center and a
/// wide group never runs into its neighbors.
public struct GlassStretchShape: Equatable, Sendable {
    /// How far each edge moves out (negative: in).
    public var top: CGFloat = 0
    public var leading: CGFloat = 0
    public var bottom: CGFloat = 0
    public var trailing: CGFloat = 0
    /// The contents move with the glass's center.
    public var contentShift: CGSize = .zero
    /// Small pieces swell their contents too (as iOS does); wide ones keep them.
    public var contentScale: CGFloat = 1

    public static let rest = GlassStretchShape()

    /// The shape of a piece of `size` held and dragged by `drag`.
    /// - Parameters:
    ///   - stretches: false for text fields, which only swell (a drag there selects text).
    ///   - limits: the most each edge may move out; keep the sides under the gap to the neighbors.
    public static func held(
        size: CGSize, drag: CGSize, stretches: Bool = true, limits: GlassStretchLimits = .sideways,
        compact: Bool = false
    ) -> GlassStretchShape {
        // A toolbar's round button swells as gently as its groups do (the big
        // swell and the growing icon read as a flash there, in a real-click
        // recording beside a group's press).
        let isSmall = !compact && size.width < GlassTuning.smallWidth
        let swellX = isSmall ? size.width * (GlassTuning.pressScaleSmall - 1) / 2 : GlassTuning.wideSwell
        let swellY = isSmall ? size.height * (GlassTuning.pressScaleSmall - 1) / 2 : GlassTuning.wideSwell * 0.5
        let along = stretches ? stretch(drag, height: size.height) : .zero
        let follow = CGSize(width: along.width * GlassTuning.follow, height: along.height * GlassTuning.follow)
        // Thinner across the drag, as if it kept its volume.
        let thin = abs(along.width) * 0.3

        var shape = GlassStretchShape()
        shape.trailing = min(swellX + max(along.width, 0) + follow.width, limits.trailing)
        shape.leading = min(swellX + max(-along.width, 0) - follow.width, limits.leading)
        shape.bottom = min(swellY + max(along.height, 0) + follow.height - thin, limits.bottom)
        shape.top = min(swellY + max(-along.height, 0) - follow.height - thin, limits.top)
        shape.contentShift = CGSize(
            width: (shape.trailing - shape.leading) / 2, height: (shape.bottom - shape.top) / 2)
        shape.contentScale = isSmall ? 1 + (GlassTuning.pressScaleSmall - 1) * 0.6 : 1
        return shape
    }

    /// The rubber-band stretch toward the drag in points, sized by the height
    /// so a wide group stretches no further than a round button.
    public static func stretch(_ drag: CGSize, height: CGFloat) -> CGSize {
        CGSize(
            width: GlassTuning.rubberBand(
                drag.width, limit: height * GlassTuning.stretchShare, resistance: GlassTuning.stretchResistance),
            height: GlassTuning.rubberBand(
                drag.height, limit: height * GlassTuning.stretchShare * 0.6,
                resistance: GlassTuning.stretchResistance))
    }

    /// The glass's frame for a resting `rect`.
    public func applied(to rect: CGRect) -> CGRect {
        CGRect(
            x: rect.minX - leading, y: rect.minY - top,
            width: rect.width + leading + trailing, height: rect.height + top + bottom)
    }
}

/// The most each edge of a held piece may move out, in points. An edge may
/// still move in (a piece stretched one way gets thinner the other way).
public struct GlassStretchLimits: Equatable, Sendable {
    public var top: CGFloat
    public var leading: CGFloat
    public var bottom: CGFloat
    public var trailing: CGFloat

    public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    /// Bars of separate pieces: the sides stay clear of the neighbors, the
    /// top and bottom are free.
    public static var sideways: GlassStretchLimits {
        GlassStretchLimits(
            top: .infinity, leading: GlassTuning.sideReach, bottom: .infinity, trailing: GlassTuning.sideReach)
    }
}
