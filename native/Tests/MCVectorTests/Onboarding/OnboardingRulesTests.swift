// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("Onboarding rules")
struct OnboardingRulesTests {
    private func opens(seen: Int = 0, isSupported: Bool = true, isAutomated: Bool = false) -> Bool {
        OnboardingRules.opensTour(seen: seen, isSupported: isSupported, isAutomated: isAutomated)
    }

    @Test("Opens where no tour was shown: a new Mac, or an update from a version without it")
    func opensOnce() {
        #expect(opens())
        #expect(!opens(seen: OnboardingRules.tourVersion))
        #expect(!opens(seen: OnboardingRules.tourVersion + 1))
    }

    @Test("Stays away before macOS 26 and in automated runs")
    func staysAway() {
        #expect(!opens(isSupported: false))
        #expect(!opens(isAutomated: true))
    }

    @Test("Captures and end-to-end checks count as automated")
    func automated() {
        #expect(OnboardingRules.isAutomated(environment: ["MC_VECTOR_E2E": "1"], arguments: []))
        #expect(OnboardingRules.isAutomated(environment: [:], arguments: ["app", "--capture-state", "X"]))
        #expect(!OnboardingRules.isAutomated(environment: ["MC_VECTOR_E2E": "0"], arguments: ["app"]))
    }
}
