// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import SwiftUI

/// Buttons that landed on a bar together, and a count that goes up with
/// each landing.
public struct GlassBarLandingEvent: Equatable, Sendable {
    public var ids: [String]
    public var count: Int
    public var time: Date

    /// The first (or only) button that landed.
    public var id: String { ids.first ?? "" }

    /// How long `id` waits before it clears: buttons further along the
    /// landing start later, so the set clears as a wave. Nil if it did not land.
    public func delay(for id: String) -> Double? {
        ids.firstIndex(of: id).map { Double($0) * GlassTuning.landingWaveStep }
    }
}

extension AnyTransition {
    /// A button taken off a bar being customized: it blurs and shrinks into
    /// the air where it was (GlassKit's take on Finder's puff of smoke).
    public static var glassDissolve: AnyTransition {
        .asymmetric(
            insertion: .glassBlur.combined(with: .opacity),
            removal: .modifier(
                active: GlassDissolve(blur: GlassTuning.removeBlur, scale: GlassTuning.removeScale, opacity: 0),
                identity: GlassDissolve(blur: 0, scale: 1, opacity: 1)))
    }
}

private struct GlassDissolve: ViewModifier {
    let blur: CGFloat
    let scale: CGFloat
    let opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: blur).scaleEffect(scale).opacity(opacity)
    }
}

/// The dropped button clears out of a blur, from the faded preview it was
/// shown as while dragged to full strength.
struct GlassBarLanding: ViewModifier {
    let id: String
    @Environment(\.glassAppearance) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Look {
        var blur: CGFloat = 0
        var opacity: Double = 1
    }

    /// How blurred a dropped button starts: enough to read as a haze around
    /// a 16 pt icon without hiding it.
    private static let landingBlur: CGFloat = 4

    /// Only this button's own landings, so another landing leaves it alone.
    @State private var landings = 0
    /// How long this landing waits before it clears (a wave across a set).
    @State private var delay: Double = 0

    func body(content: Content) -> some View {
        if GlassMotion(appearance: appearance, systemReducesMotion: reduceMotion).morph == nil {
            content
        } else {
            let wait = delay * appearance.slowdown
            content.keyframeAnimator(initialValue: Look(), trigger: landings) { content, look in
                content.blur(radius: look.blur).opacity(look.opacity)
            } keyframes: { _ in
                // Starts clearing at once: the bar's 9 pt, held, hid a lone
                // icon for 0.15 s in a recording, so it looked gone, not blurred.
                KeyframeTrack(\.blur) {
                    LinearKeyframe(Self.landingBlur, duration: 0.01)
                    LinearKeyframe(Self.landingBlur, duration: wait)
                    CubicKeyframe(0, duration: 0.32 * appearance.slowdown)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(0.45, duration: 0.01)
                    LinearKeyframe(0.45, duration: wait)
                    CubicKeyframe(1, duration: 0.3 * appearance.slowdown)
                }
            }
            .onChange(of: GlassBarDrag.shared.landing.count) { clear() }
            // A drop that starts a group draws the button anew.
            .onAppear {
                if -GlassBarDrag.shared.landing.time.timeIntervalSinceNow < 0.3 { clear() }
            }
        }
    }

    private func clear() {
        let landing = GlassBarDrag.shared.landing
        guard let wait = landing.delay(for: id), landings != landing.count else { return }
        GlassDebug.log("bar.drop", "landed blur id=\(id) delay=\(wait)")
        delay = wait
        landings = landing.count
    }
}
