// SPDX-License-Identifier: GPL-3.0-or-later
import GlassKit
import SwiftUI

/// How GlassKit behaves in this app. Every window's root takes it, so no
/// window falls back to GlassKit's own defaults.
struct AppGlass: ViewModifier {
    /// Apple's own press on glass, not GlassKit's spring.
    static let pressStyle = GlassPressStyle.system
    let haptics: Bool

    func body(content: Content) -> some View {
        content
            .environment(\.glassPressStyle, Self.pressStyle)
            .environment(\.glassHaptics, haptics)
    }
}

extension View {
    func appGlass(haptics: Bool) -> some View {
        modifier(AppGlass(haptics: haptics))
    }
}
