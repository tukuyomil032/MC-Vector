// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The springs GlassKit moves with, resolved against Reduce Motion and the
/// appearance's slowdown. Nil means "no animation".
struct GlassMotion {
    let appearance: GlassAppearance
    let systemReducesMotion: Bool

    private var reduces: Bool { appearance.reducesMotion ?? systemReducesMotion }

    /// Pieces of glass appearing, leaving and changing shape.
    var morph: Animation? {
        reduces ? nil : .spring(response: 0.42 * appearance.slowdown, dampingFraction: 0.78)
    }

    /// A selection sliding between segments.
    var slide: Animation? {
        reduces ? nil : .spring(response: 0.34 * appearance.slowdown, dampingFraction: 0.82)
    }

    /// Glass swelling under a press and following the pointer: quick and firm.
    var press: Animation? {
        reduces ? nil : .spring(response: 0.2 * appearance.slowdown, dampingFraction: 0.72)
    }

    /// Letting go: loose enough to dip below rest size once before settling,
    /// like iOS glass does.
    var release: Animation? {
        reduces ? nil : .spring(response: 0.38 * appearance.slowdown, dampingFraction: 0.48)
    }

    /// Groups melting together, tearing apart and trading places; a little
    /// overshoot so they settle a few points past and come back.
    var liquid: Animation? {
        reduces ? nil : .spring(response: 0.36 * appearance.slowdown, dampingFraction: 0.68)
    }

    /// Small state changes such as a focus ring or a chevron turning.
    var quick: Animation? {
        reduces ? nil : .easeOut(duration: 0.15 * appearance.slowdown)
    }
}

/// Blurs a piece of glass while it changes shape (see AnyTransition.glassBlur).
private struct GlassBlur: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

extension AnyTransition {
    /// Glass coming in or going out blurs through the change, as iOS glass
    /// does while it flows into a new shape. Combine it with a move or scale.
    public static var glassBlur: AnyTransition {
        .modifier(active: GlassBlur(radius: GlassTuning.morphBlur), identity: GlassBlur(radius: 0))
    }
}

/// Reads the environment GlassMotion needs.
struct GlassMotionReader<Content: View>: View {
    @Environment(\.glassAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder var content: (GlassMotion) -> Content

    var body: some View {
        content(GlassMotion(appearance: appearance, systemReducesMotion: reduceMotion))
    }
}
