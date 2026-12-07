// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

enum GlassDropDentPhase: Equatable, Sendable {
    case rest
    case dented
    case rebound
}

struct GlassDropDent {
    /// Scale for each phase of the brief landing motion.
    static func scale(for phase: GlassDropDentPhase) -> CGFloat {
        return switch phase {
        case .rest:
            1
        case .dented:
            GlassTuning.dropDentScale
        case .rebound:
            GlassTuning.dropReboundScale
        }
    }

    /// Advances the landing motion. A targeted crumb dents from any phase;
    /// otherwise the dent rebounds once and then settles at rest.
    static func phase(after phase: GlassDropDentPhase, targeted: Bool) -> GlassDropDentPhase {
        if targeted { return .dented }

        return switch phase {
        case .rest, .rebound:
            .rest
        case .dented:
            .rebound
        }
    }
}

/// Sinks the view a little while a drag is over it (a dent) and springs it
/// back past its size once the drag leaves or drops, as glass pressed and let
/// go does. Nothing moves under Reduce Motion.
private struct GlassDropDentModifier: ViewModifier {
    let isTargeted: Bool
    @State private var phase = GlassDropDentPhase.rest
    @Environment(\.glassHaptics) private var haptics

    func body(content: Content) -> some View {
        GlassMotionReader { motion in
            content
                .scaleEffect(GlassDropDent.scale(for: phase))
                .onChange(of: isTargeted) { _, targeted in
                    let next = GlassDropDent.phase(after: phase, targeted: targeted)
                    if next == .dented, phase != .dented { GlassHaptics.tap("dropDent", enabled: haptics) }
                    guard let press = motion.press, let release = motion.release else {
                        phase = .rest
                        return
                    }
                    withAnimation(next == .dented ? press : release) { phase = next }
                    guard next == .rebound else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(GlassMotion.scaled(0.12, slowdown: 1)))
                        guard phase == .rebound else { return }
                        withAnimation(release) {
                            phase = GlassDropDent.phase(after: phase, targeted: false)
                        }
                    }
                }
        }
    }
}

extension View {
    /// Dents the view while `isTargeted` (a drag over a drop target) and
    /// springs it back when the drag leaves or drops.
    public func glassDropDent(isTargeted: Bool) -> some View {
        modifier(GlassDropDentModifier(isTargeted: isTargeted))
    }
}
