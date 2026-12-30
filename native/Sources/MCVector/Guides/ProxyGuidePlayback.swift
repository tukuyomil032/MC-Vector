// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Which scene plays and how far it is. A scene repeats after a rest. The position
/// follows from the moment it started, so dropped frames never make it late.
struct ProxyGuidePlayback: Equatable, Sendable {
    /// Seconds between the end of the movement and its next start.
    static let rest = 3.5
    /// The last part of the rest, in which the end turns into the start.
    static let rewind = 0.5

    private(set) var scene: ProxyGuideScene
    private var position: Double
    private var startedAt: Date?

    /// Waits at the start of the scene until it plays.
    init(scene: ProxyGuideScene = .overview) {
        self.scene = scene
        position = 0
    }

    var isPlaying: Bool { startedAt != nil }

    /// Seconds from the start of a scene to its first repeat.
    private var firstRun: Double { scene.duration + Self.rest }

    /// Seconds into the scene, never past its end.
    func time(at date: Date) -> Double { min(cycleTime(at: date), scene.duration) }

    /// How far the end has turned back into the repeat's start, from 0 to 1.
    func rewound(at date: Date) -> Double {
        max(0, (cycleTime(at: date) - (firstRun - Self.rewind)) / Self.rewind)
    }

    mutating func play(at date: Date) {
        guard !isPlaying else { return }
        startedAt = date
    }

    mutating func pause(at date: Date) {
        position = cycleTime(at: date)
        startedAt = nil
    }

    /// Plays another scene from its start.
    mutating func go(to scene: ProxyGuideScene, at date: Date) {
        self.scene = scene
        position = 0
        startedAt = date
    }

    /// Stops on one moment of a scene.
    mutating func rest(on scene: ProxyGuideScene, at time: Double) {
        self.scene = scene
        position = min(max(time, 0), scene.duration)
        startedAt = nil
    }

    private func cycleTime(at date: Date) -> Double {
        let time = position + (startedAt.map { max(0, date.timeIntervalSince($0)) } ?? 0)
        guard time >= firstRun else { return time }
        let start = scene.repeatStart
        return start + (time - firstRun).truncatingRemainder(dividingBy: firstRun - start)
    }
}
