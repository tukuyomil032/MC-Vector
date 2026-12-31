// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import QuartzCore

/// The three kinds a Mac's trackpad has. Strength and length cannot be chosen, so moments differ
/// by kind and rhythm.
enum TourHapticKind: String, CaseIterable, Identifiable, Sendable {
    case alignment, levelChange, generic

    var id: String { rawValue }

    var pattern: NSHapticFeedbackManager.FeedbackPattern {
        switch self {
        case .alignment: .alignment
        case .levelChange: .levelChange
        case .generic: .generic
        }
    }
}

enum TourHapticMoment: String, CaseIterable, Identifiable, Sendable {
    case setting, next, arrival, gathering, merge, takeoff, landing

    var id: String { rawValue }
}

struct TourHapticTap: Equatable, Sendable {
    /// Seconds after the score begins.
    let time: Double
    let kind: TourHapticKind
}

/// Which taps belong to which moment.
struct TourHapticScore: Equatable, Sendable {
    var kinds: [TourHapticMoment: TourHapticKind] = [
        .setting: .alignment, .next: .generic, .arrival: .levelChange, .gathering: .alignment,
        .merge: .levelChange, .takeoff: .alignment, .landing: .levelChange,
    ]
    /// How many taps lead up to the merge.
    var gatheringTaps = 18

    static let gatheringDuration = 1.0

    func kind(_ moment: TourHapticMoment) -> TourHapticKind { kinds[moment] ?? .generic }

    /// Faster and faster while the icons come together, then one as they become the app's icon.
    var gathering: [TourHapticTap] {
        let taps = (0..<gatheringTaps).map { index in
            let left = 1 - Double(index) / Double(gatheringTaps)
            return TourHapticTap(time: Self.gatheringDuration * (1 - pow(left, 1.6)), kind: kind(.gathering))
        }
        return taps + [TourHapticTap(time: Self.gatheringDuration, kind: kind(.merge))]
    }

    /// The icon's way to the About page, counted from the start of `TourEnding`.
    var flight: [TourHapticTap] {
        let jumps = TourEnding.takeoffs.map { TourHapticTap(time: $0, kind: kind(.takeoff)) }
        var lands = TourEnding.landings.map { TourHapticTap(time: $0, kind: kind(.landing)) }
        // The last one is felt twice, as it gives way and comes to rest.
        if let last = TourEnding.landings.last { lands.append(TourHapticTap(time: last + 0.09, kind: kind(.landing))) }
        return (jumps + lands).sorted { $0.time < $1.time }
    }
}

/// Plays the tour's taps. macOS plays them only while a finger is on the trackpad.
@MainActor
@Observable
final class TourHaptics {
    var score = TourHapticScore()
    @ObservationIgnored private let perform: (TourHapticKind) -> Void
    @ObservationIgnored private var run: Task<Void, Never>?

    init(
        perform: @escaping (TourHapticKind) -> Void = {
            NSHapticFeedbackManager.defaultPerformer.perform($0.pattern, performanceTime: .now)
        }
    ) { self.perform = perform }

    /// For the tour itself. Automated runs only write down what would be played.
    static func app() -> TourHaptics {
        #if DEBUG
            if OnboardingRules.isAutomated(
                environment: ProcessInfo.processInfo.environment, arguments: CommandLine.arguments)
            {
                return TourHaptics { CaptureState.signal("[haptic] \($0.rawValue) \(CACurrentMediaTime())") }
            }
        #endif
        return TourHaptics()
    }

    func tap(_ moment: TourHapticMoment) { perform(score.kind(moment)) }

    /// Plays `taps` from `delay` seconds on. Another run takes its place.
    func play(_ taps: [TourHapticTap], after delay: Double = 0) {
        stop()
        let start = ContinuousClock.now
        run = Task { [perform] in
            for (index, tap) in taps.enumerated() {
                // Each time is counted from the start, so that small delays do not add up.
                try? await Task.sleep(until: start + .seconds(delay + tap.time), tolerance: .milliseconds(1))
                guard !Task.isCancelled else { return }
                let elapsed = (ContinuousClock.now - start) / .seconds(1) - delay
                if !Self.isOverdue(index, in: taps, at: elapsed) { perform(tap.kind) }
            }
        }
    }

    /// While the app was busy the next tap came due too: both at once feel like one bump.
    nonisolated static func isOverdue(_ index: Int, in taps: [TourHapticTap], at elapsed: Double) -> Bool {
        index + 1 < taps.count && elapsed >= taps[index + 1].time
    }

    func stop() {
        run?.cancel()
        run = nil
    }
}
