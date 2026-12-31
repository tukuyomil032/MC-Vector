// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The whole welcome tour: the opening film, then the pages.
struct WelcomeTourView: View {
    let flow: TourFlow
    let preferences: TourPreferences
    var playsFilm = true
    let onFinish: () -> Void
    let onSkip: () -> Void
    let onClose: () -> Void
    /// The film was watched to its end: its last picture is the first page's icon.
    @State private var iconIsThere = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            // The film is nothing but motion. Whether it is over is read from the flow: the stage
            // draws this same value again in new windows when a screen comes or goes.
            if playsFilm, !flow.filmIsOver, !reduceMotion {
                TourOpeningPlayer(duration: TourOpening.duration, onEnd: filmEnded, onClose: onClose) {
                    TourOpeningFilm(time: $0, isPlaying: $1)
                }
                .transition(.opacity)
            } else {
                TourView(
                    flow: flow, preferences: preferences, iconIsThere: iconIsThere, onFinish: onFinish,
                    onSkip: onSkip, onClose: onClose
                )
                .transition(.opacity)
            }
        }
    }

    private func filmEnded(wasSkipped: Bool) {
        // No fade between the film's icon and the page's: they are the same picture.
        if wasSkipped {
            withAnimation(.easeOut(duration: 0.35)) { flow.filmIsOver = true }
        } else {
            iconIsThere = true
            flow.filmIsOver = true
        }
    }
}
