// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// When the welcome tour opens by itself: once for everyone, whether the app is new on this Mac
/// or was updated from a version without the tour.
enum OnboardingRules {
    /// Raise it only when the tour changed so much that everyone should see it again.
    static let tourVersion = 1
    static let tourVersionKey = "onboarding.tourVersion"

    /// The tour's glass and light need macOS 26.
    static var supportsTour: Bool {
        if #available(macOS 26, *) { true } else { false }
    }

    /// `seen` is the last tour this Mac showed; 0 when there was none.
    static func opensTour(seen: Int, isSupported: Bool, isAutomated: Bool) -> Bool {
        isSupported && !isAutomated && seen < tourVersion
    }

    static let guideShownKey = "onboarding.guideShown"

    /// Where there is no tour, the setup guide opens by itself: once, for people without a server.
    static func opensGuide(wasShown: Bool, supportsTour: Bool, hasServers: Bool, isAutomated: Bool) -> Bool {
        !supportsTour && !wasShown && !hasServers && !isAutomated
    }

    /// Tests, captures and the end-to-end checks look at the app itself.
    static func isAutomated(environment: [String: String], arguments: [String]) -> Bool {
        environment["MC_VECTOR_E2E"] == "1" || arguments.contains("--capture-state")
    }
}
