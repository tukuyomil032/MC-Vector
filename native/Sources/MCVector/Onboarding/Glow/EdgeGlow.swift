// SPDX-License-Identifier: GPL-3.0-or-later

import Aurora
import Foundation
import Observation

/// The state of the light around the screen: what it answers to and how colorful it is.
@MainActor
@Observable
final class EdgeGlow {
    /// Whether the colors come in evenly or mostly toward the end.
    enum Coloring: String, CaseIterable, Sendable {
        case even, late

        func color(at progress: Double) -> Double { self == .even ? progress : pow(progress, 2.2) }
    }

    var style: TourGlowStyle
    var tuning = TourGlowTuning()
    var coloring = Coloring.even
    /// How far the tour has come, 0 to 1.
    private(set) var progress: Double
    private(set) var pulses: [TourGlowPulse] = []
    /// Only the `fire` style uses Aurora's own burst: its colors jump when it is fired again.
    let burster = AuroraGlow.Burster()

    @ObservationIgnored let began: Date
    @ObservationIgnored private var former: Double
    @ObservationIgnored private var changed = -10.0

    static let colorChange = 0.9

    /// A tour that starts further on has that page's colors from the beginning.
    init(style: TourGlowStyle = .breath, progress: Double = 0, began: Date = .now) {
        self.style = style
        self.progress = progress
        former = progress
        self.began = began
    }

    func time(at date: Date) -> Double { date.timeIntervalSince(began) }

    /// `delay` is the time until the event itself; a merge builds up to it.
    func react(to event: TourGlowEvent, after delay: Double = 0, at date: Date = .now) {
        let now = time(at: date)
        pulses.removeAll { now - $0.start > TourGlowMotion.memory }
        pulses.append(TourGlowPulse(event: event, start: now + delay))
        if style == .fire, delay == 0 { burster.fire() }
    }

    func go(to progress: Double, at date: Date = .now) {
        guard progress != self.progress else { return }
        let now = time(at: date)
        former = shownProgress(at: now)
        changed = now
        self.progress = progress
    }

    /// The pages are left before a merge: it does not come.
    func cancelMerge(at date: Date = .now) {
        let now = time(at: date)
        pulses.removeAll { $0.event == .merge && $0.start > now }
    }

    /// The progress whose colors are shown, on its way to the newest one.
    func shownProgress(at time: Double) -> Double {
        former + (progress - former) * TourGlowMotion.ease((time - changed) / Self.colorChange)
    }

    func palette(at time: Double) -> AuroraGlow.Palette {
        TourGlowPalette.palette(at: coloring.color(at: shownProgress(at: time)))
    }

    /// Before and after the last step, for the style that repaints the edge in one stroke.
    var strokePalettes: (old: AuroraGlow.Palette, new: AuroraGlow.Palette) {
        (
            TourGlowPalette.palette(at: coloring.color(at: former)),
            TourGlowPalette.palette(at: coloring.color(at: progress))
        )
    }
}
