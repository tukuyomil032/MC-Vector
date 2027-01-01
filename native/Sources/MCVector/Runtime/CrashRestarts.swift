// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore

/// Counts the automatic restarts of crashed servers (Tauri automation.rs). Only
/// decides; `ServerRuntime` waits and starts the server.
struct CrashRestarts {
    /// A server that ran this long counts as recovered: its next crash is the first again.
    static let stableTime: TimeInterval = 60

    enum Decision: Equatable {
        case restart(attempt: Int)
        case limitReached
    }

    private var attempts: [String: Int] = [:]
    private var onlineSince: [String: Date] = [:]

    mutating func cameOnline(_ serverID: String, at now: Date = .now) {
        onlineSince[serverID] = now
    }

    /// A start or stop that was asked for begins a new count.
    mutating func reset(_ serverID: String) {
        attempts[serverID] = nil
        onlineSince[serverID] = nil
    }

    /// The server went down by itself.
    mutating func crashed(_ serverID: String, settings: AutoRestart, at now: Date = .now) -> Decision {
        if let since = onlineSince.removeValue(forKey: serverID), now.timeIntervalSince(since) >= Self.stableTime {
            attempts[serverID] = nil
        }
        let attempt = attempts[serverID, default: 0] + 1
        guard attempt <= Int(settings.maxAttempts) else { return .limitReached }
        attempts[serverID] = attempt
        return .restart(attempt: attempt)
    }
}
