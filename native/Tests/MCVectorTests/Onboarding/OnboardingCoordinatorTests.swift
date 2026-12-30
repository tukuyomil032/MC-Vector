// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@MainActor
@Suite("Onboarding coordinator")
struct OnboardingCoordinatorTests {
    @Test("A tour that ended is remembered at the next launch")
    func remembers() throws {
        let suite = "onboarding-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let make = { OnboardingCoordinator(defaults: defaults, isSupported: true, isAutomated: false) }
        let first = make()
        #expect(first.opensTourAtLaunch)
        first.endTour()
        #expect(!first.showsTour)
        #expect(!make().opensTourAtLaunch)
    }

    @Test("The icon stays with Reduce Motion, and while Settings has unsaved edits")
    func whenTheIconFlies() {
        #expect(OnboardingCoordinator.flies(reduceMotion: false, hasUnsavedEdits: false))
        #expect(!OnboardingCoordinator.flies(reduceMotion: true, hasUnsavedEdits: false))
        #expect(!OnboardingCoordinator.flies(reduceMotion: false, hasUnsavedEdits: true))
    }

    @Test("An automated run leaves no trace in the person's own settings")
    func automatedRunsAreNotRemembered() throws {
        let suite = "onboarding-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        OnboardingCoordinator(defaults: defaults, isSupported: true, isAutomated: true).endTour()
        #expect(OnboardingCoordinator(defaults: defaults, isSupported: true, isAutomated: false).opensTourAtLaunch)
    }
}
