// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Where the film is. The place is worked out from when it started, so nothing ticks here.
struct TourClock: Equatable, Sendable {
    let duration: Double
    /// Film seconds per second.
    private(set) var rate = 1.0
    /// Where it stood at `startedAt`, or stands while paused.
    private var position = 0.0
    private var startedAt: Date?

    init(duration: Double) { self.duration = duration }

    var isPlaying: Bool { startedAt != nil }

    func time(at date: Date) -> Double {
        let passed = startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0
        return min(position + passed * rate, duration)
    }

    func hasEnded(at date: Date) -> Bool { time(at: date) >= duration }

    /// Plays on, or from the start once it has ended.
    mutating func play(at date: Date) {
        guard !isPlaying || hasEnded(at: date) else { return }
        position = hasEnded(at: date) ? 0 : time(at: date)
        startedAt = date
    }

    mutating func pause(at date: Date) {
        position = time(at: date)
        startedAt = nil
    }

    /// Goes to a moment, and keeps playing if it was.
    mutating func seek(to time: Double, at date: Date) {
        position = min(max(time, 0), duration)
        if isPlaying { startedAt = date }
    }

    mutating func setRate(_ rate: Double, at date: Date) {
        position = time(at: date)
        if isPlaying { startedAt = date }
        self.rate = rate
    }

    /// Goes to the last picture.
    mutating func skip() {
        position = duration
        startedAt = nil
    }
}
