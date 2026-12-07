// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Limits how often a haptic is allowed to play.
struct GlassHapticGate {
    var interval: Double
    private(set) var lastPlayed: Double?

    init(interval: Double = GlassTuning.hapticInterval) {
        self.interval = interval
        lastPlayed = nil
    }

    /// Records and allows a haptic only when enabled and outside the cooldown.
    mutating func shouldPlay(at now: Double, enabled: Bool) -> Bool {
        guard enabled else { return false }
        if let lastPlayed, now - lastPlayed < interval { return false }
        lastPlayed = now
        return true
    }
}

extension EnvironmentValues {
    /// Haptic taps when glass tears off or melts (opt-in, off by default).
    @Entry public var glassHaptics: Bool = false
}

/// Opt-in haptic feedback for GlassKit interactions.
@MainActor
public enum GlassHaptics {
    private static var gate = GlassHapticGate()

    /// Plays a throttled alignment haptic when enabled.
    public static func tap(_ reason: String, enabled: Bool) {
        let time = ProcessInfo.processInfo.systemUptime
        guard gate.shouldPlay(at: time, enabled: enabled) else {
            GlassDebug.log("haptics", "skip \(reason)")
            return
        }

        GlassDebug.log("haptics", "fire \(reason)")
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
