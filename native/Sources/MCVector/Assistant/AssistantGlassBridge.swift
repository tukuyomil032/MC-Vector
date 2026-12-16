// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantUI
import GlassKit
import SwiftUI

/// Passes GlassKit's "macOS 15 look" switch to the assistant's own glass, so the
/// UI Playground can show the fallback on macOS 26. AIAssistantUI stays free of GlassKit.
private struct AssistantGlassBridge: ViewModifier {
    @Environment(\.glassAppearance) private var appearance
    @Environment(\.assistantGlassStyle) private var style

    func body(content: Content) -> some View {
        content.environment(\.assistantGlassStyle, style.following(appearance))
    }
}

extension AssistantGlassStyle {
    /// This style with GlassKit's fallback switch applied; the provider is kept.
    func following(_ appearance: GlassAppearance) -> AssistantGlassStyle {
        var style = self
        style.forcesFallback = appearance.forcesFallback
        return style
    }
}

extension View {
    /// Draws the assistant's glass the way the surrounding GlassKit appearance asks.
    func assistantGlassFollowsGlassKit() -> some View {
        modifier(AssistantGlassBridge())
    }
}
