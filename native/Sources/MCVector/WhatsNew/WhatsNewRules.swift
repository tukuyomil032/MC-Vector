// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// A version as MC-Vector's releases are numbered: X.Y.Z, or X.Y.Z-beta.N (scripts/release-version.mjs).
struct AppVersion: Hashable, Comparable, Sendable, CustomStringConvertible {
    let numbers: [Int]
    /// nil in a stable version.
    let beta: Int?

    init?(_ text: String) {
        guard let match = text.wholeMatch(of: /(\d+)\.(\d+)\.(\d+)(?:-beta\.(\d+))?/),
            let major = Int(match.1), let minor = Int(match.2), let patch = Int(match.3)
        else { return nil }
        numbers = [major, minor, patch]
        if let text = match.4 {
            guard let number = Int(text) else { return nil }
            beta = number
        } else {
            beta = nil
        }
    }

    var isStable: Bool { beta == nil }

    var description: String {
        numbers.map(String.init).joined(separator: ".") + (beta.map { "-beta.\($0)" } ?? "")
    }

    /// The betas of a version come before it.
    static func < (left: Self, right: Self) -> Bool {
        if left.numbers != right.numbers { return left.numbers.lexicographicallyPrecedes(right.numbers) }
        return left.beta ?? .max < right.beta ?? .max
    }
}

/// When the new features open by themselves: once after an update to a stable version.
enum WhatsNewRules {
    /// The version whose features were seen last, or the one MC-Vector came to this Mac with.
    static let seenVersionKey = "whatsNew.seenVersion"
    /// Sparkle sets it at the first launch of every version that updates itself.
    static let sparkleLaunchedKey = "SUHasLaunchedBefore"

    /// What earlier launches left on this Mac.
    struct Traces: Equatable, Sendable {
        var seenVersion: String?
        var tourVersion = 0
        var sparkleLaunched = false
        /// Also when the list could not be read.
        var mayHaveServers = false

        /// To someone new everything is new: the tour is for them.
        var isFirstInstall: Bool {
            seenVersion == nil && tourVersion == 0 && !sparkleLaunched && !mayHaveServers
        }
    }

    /// The version whose features are shown: the newest one the person has not seen, up to theirs.
    static func version(current: AppVersion, seen: AppVersion?, described: [AppVersion]) -> AppVersion? {
        guard current.isStable else { return nil }
        return described.filter { version in
            version.isStable && version <= current && seen.map { $0 < version } ?? true
        }.max()
    }
}

/// Whether this is a good moment to come in front of what the person does.
struct WhatsNewMoment: Equatable, Sendable {
    /// The main window is the one being used.
    var isInFront = true
    /// A sheet, an alert, the palette or a confirmation.
    var hasSheet = false
    var isTyping = false
    /// The welcome tour or the setup guide.
    var isGuided = false

    /// Not now, and not later in this launch either.
    var isBusy: Bool { hasSheet || isTyping || isGuided }
}
