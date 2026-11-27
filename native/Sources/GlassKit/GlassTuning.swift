// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics

/// The numbers GlassKit's own glass motion is built from, in one place. They
/// were read frame by frame off iOS 26 Liquid Glass (a 60 fps recording of a
/// toolbar), because macOS 26 glass moves much less under a pointer.
public enum GlassTuning {
    // MARK: Press

    /// A small piece of glass (a round or short button) grows this much while held.
    public static let pressScaleSmall: CGFloat = 1.22
    /// A wide piece (a search field, a long group) grows by points instead, so
    /// a long group does not grow by tens of points.
    public static let wideSwell: CGFloat = 3
    /// Pieces narrower than this count as small.
    public static let smallWidth: CGFloat = 70
    /// How bright the pressed glass gets, and the spot that follows the pointer.
    public static let pressGlow: Double = 0.22
    public static let pointerGlow: Double = 0.35

    // MARK: Stretch

    /// The most a held piece stretches toward the pointer, as a share of its
    /// height (not its width: a wide group stretches as far as a round button).
    public static let stretchShare: CGFloat = 0.16
    /// Points of drag that use up about half the stretch (rubber band).
    public static let stretchResistance: CGFloat = 90
    /// How far the piece itself follows the pointer, as a share of the stretch.
    public static let follow: CGFloat = 0.35
    /// The most an edge moves out sideways, so a held group keeps a few points
    /// from its neighbors.
    public static var sideReach: CGFloat { groupGap - 3 }

    // MARK: Shader

    /// The most the shader pulls a held piece's contents toward the drag.
    public static let contentPull: CGFloat = 3
    /// Red and blue split this far apart near the edge (a prism-like fringe).
    public static let chroma: CGFloat = 0.6
    /// How bright the rim gets on the side being pulled.
    public static let rimLight: Double = 0.55

    /// Rubber band: grows with the drag but never past `limit`.
    public static func rubberBand(_ drag: CGFloat, limit: CGFloat, resistance: CGFloat) -> CGFloat {
        let magnitude = abs(drag)
        let amount = limit * (1 - 1 / (magnitude / resistance + 1))
        return drag < 0 ? -amount : amount
    }

    // MARK: Melting and morphing

    /// The blur that lets neighbors melt into one shape (bigger = thicker necks
    /// and a longer pull before a piece tears off).
    public static let meltRadius: CGFloat = 7
    /// Gap between separate groups at rest.
    public static let groupGap: CGFloat = 10
    /// While contents change, they blur this much at the midpoint.
    public static let morphBlur: CGFloat = 9
}
