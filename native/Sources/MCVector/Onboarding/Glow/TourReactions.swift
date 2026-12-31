// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Passes what happens in the tour on to the light and the trackpad.
struct TourReactions: ViewModifier {
    let flow: TourFlow
    let preferences: TourPreferences
    let glow: EdgeGlow
    let haptics: TourHaptics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// When a page that turns in has come to rest, as far as the eye can tell.
    static let arrival = 0.5

    func body(content: Content) -> some View {
        content
            .onChange(of: flow.steps) { step() }
            .onChange(of: flow.page, initial: true) { goToPage() }
            // Switching the last AI off takes a page out of the tour.
            .onChange(of: preferences.hasAI) { goToPage() }
            .onChange(of: preferences.choices) {
                glow.react(to: .setting)
                haptics.tap(.setting)
            }
            .onChange(of: flow.landing) {
                guard flow.landing != nil else { return }
                haptics.play(haptics.score.flight, after: flow.flightStart.timeIntervalSinceNow)
            }
            .onChange(of: flow.isLeaving) { haptics.stop() }
            .onDisappear { haptics.stop() }
    }

    /// With Reduce Motion the app's icon is there at once, without a run of taps.
    static func merges(on page: TourPage, reduceMotion: Bool) -> Bool { page == .ready && !reduceMotion }

    private func goToPage() {
        glow.go(to: TourGlowPalette.progress(of: flow.page, hasAI: preferences.hasAI))
    }

    private func step() {
        glow.cancelMerge()
        glow.react(to: flow.movesForward ? .next : .back)
        haptics.tap(.next)
        let merges = Self.merges(on: flow.page, reduceMotion: reduceMotion)
        if merges { glow.react(to: .merge, after: TourGathering.merge) }
        haptics.play(haptics.score.arrival(merges: merges))
    }
}

extension TourHapticScore {
    /// What follows a step: the page comes to rest and, on the last one, the icons become one.
    func arrival(merges: Bool) -> [TourHapticTap] {
        let rest = [TourHapticTap(time: TourReactions.arrival, kind: kind(.arrival))]
        guard merges else { return rest }
        let begins = TourGathering.merge - Self.gatheringDuration
        return rest + gathering.map { TourHapticTap(time: $0.time + begins, kind: $0.kind) }
    }
}
