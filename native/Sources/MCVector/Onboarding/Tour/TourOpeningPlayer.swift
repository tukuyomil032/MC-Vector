// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// Plays the welcome film with its controls, over a dimmed desktop.
struct TourOpeningPlayer<Film: View>: View {
    /// The film ran to its end, or was skipped (true).
    let onEnd: (Bool) -> Void
    let onClose: () -> Void
    /// The picture at one moment, and whether the film is running.
    let film: (Double, Bool) -> Film
    @State private var clock: TourClock

    init(
        duration: Double, onEnd: @escaping (Bool) -> Void, onClose: @escaping () -> Void,
        @ViewBuilder film: @escaping (Double, Bool) -> Film
    ) {
        self.onEnd = onEnd
        self.onClose = onClose
        self.film = film
        var clock = TourClock(duration: duration)
        clock.play(at: .now)
        _clock = State(initialValue: clock)
    }

    var body: some View {
        TimelineView(.animation(paused: !clock.isPlaying)) { context in
            let now = clock.isPlaying ? context.date : .now
            film(clock.time(at: now), clock.isPlaying)
                .onChange(of: clock.hasEnded(at: now)) { _, ended in
                    // Skipping also puts the clock at the end; that has been reported already.
                    guard ended, clock.isPlaying else { return }
                    clock.pause(at: .now)
                    onEnd(false)
                }
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) { Image(systemName: "xmark").frame(width: 18, height: 18) }
                .help(L10n.t("common.close"))
                .accessibilityLabel(L10n.t("common.close"))
                .padding(28)
        }
        .overlay(alignment: .bottom) { controls.padding(.bottom, 36) }
        .glassButtonStyle()
        .controlSize(.large)
        .environment(\.colorScheme, .dark)
        // The first picture may take a moment; the film starts with it.
        .onAppear { clock.seek(to: 0, at: .now) }
    }

    private var controls: some View {
        let title = L10n.t(clock.isPlaying ? "onboarding.tour.pause" : "onboarding.tour.play")
        return HStack(spacing: 12) {
            Button {
                if clock.isPlaying { clock.pause(at: .now) } else { clock.play(at: .now) }
            } label: {
                Image(systemName: clock.isPlaying ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 18, height: 18)
            }
            .keyboardShortcut(.space, modifiers: [])
            .help(title)
            .accessibilityLabel(title)
            Button(L10n.t("onboarding.tour.skipFilm")) {
                clock.pause(at: .now)
                onEnd(true)
            }
        }
    }
}
