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
    public static let groupGap: CGFloat = 8
    /// Padding inside a group of several buttons, at each end.
    public static let groupPadding: CGFloat = 4
    /// A space's slot while customizing: it sits in the gap between two
    /// groups without widening it, so the bar does not move.
    public static let spaceWidth: CGFloat = 8

    // MARK: Toolbar (measured off macOS 26 Finder, 2 px = 1 pt)

    /// The glass height of a toolbar piece, and a lone round button's width.
    public static let toolbarHeight: CGFloat = 36
    /// A button inside a group (Finder's four views: 160 pt).
    public static let toolbarButtonWidth: CGFloat = 38
    /// A pull-down button with its chevron (Finder's Group and Action menus).
    public static let toolbarMenuWidth: CGFloat = 47
    /// From the last piece to the window's edge.
    public static let toolbarEdgeInset: CGFloat = 8
    /// While contents change, they blur this much at the midpoint.
    public static let morphBlur: CGFloat = 9

    // MARK: Customizing

    /// A bar being customized lifts this much, so it reads as something to
    /// pick up rather than press.
    public static let editLift: CGFloat = 1.02
    /// A button taken off the bar melts away: it blurs this much and shrinks
    /// to this share of its size.
    public static let removeBlur: CGFloat = 12
    public static let removeScale: CGFloat = 0.2
    /// Buttons put back together (the default set) clear one after another,
    /// left to right, this far apart in seconds.
    public static let landingWaveStep: Double = 0.03

    // MARK: Tearing off

    /// A piece torn off a field floats this far above it (its own gap, past
    /// the melt radius, so no neck is left between them).
    public static let tearGap: CGFloat = 10
    /// Tucked into its field, the piece shrinks to this share of its size, so
    /// it sits wholly inside the field's glass.
    public static let tuckedShare: CGFloat = 0.5

    // MARK: Drop targets

    /// A folder under a dragged item sinks to this scale (a dent), and springs
    /// back past 1 when it is let go.
    public static let dropDentScale: CGFloat = 0.94
    /// How far past its size the folder bounces back when the drag leaves or drops.
    public static let dropReboundScale: CGFloat = 1.03

    // MARK: App-wide

    /// Maximum blur while a backup progresses.
    public static let progressBlur: CGFloat = 3
    /// Haptic taps closer together than this (seconds) are merged into one.
    public static let hapticInterval: Double = 0.15
}
