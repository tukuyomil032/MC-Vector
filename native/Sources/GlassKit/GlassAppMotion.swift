// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// A blur cue that tracks progress during backup work.
enum GlassProgressFocus {
    /// Starts blurred and clears as the backup progresses, or immediately for reduced motion.
    static func blur(
        fraction: Double, reduces: Bool, maximum: CGFloat = GlassTuning.progressBlur
    ) -> CGFloat {
        guard !reduces else { return 0 }
        let clamped = min(max(fraction, 0), 1)
        return maximum * CGFloat(1 - clamped)
    }
}

/// Blurs a backup being made a little, clearing as `fraction` reaches 1.
private struct GlassProgressFocusModifier: ViewModifier {
    let fraction: Double
    let maximum: CGFloat

    func body(content: Content) -> some View {
        GlassMotionReader { motion in
            content.blur(
                radius: GlassProgressFocus.blur(fraction: fraction, reduces: motion.morph == nil, maximum: maximum))
        }
    }
}

extension View {
    /// Starts slightly blurred and sharpens as `fraction` (0...1) grows, for
    /// work in progress such as a backup being made. Nothing under Reduce Motion.
    public func glassProgressFocus(_ fraction: Double, maximum: CGFloat = GlassTuning.progressBlur) -> some View {
        modifier(GlassProgressFocusModifier(fraction: fraction, maximum: maximum))
    }
}
