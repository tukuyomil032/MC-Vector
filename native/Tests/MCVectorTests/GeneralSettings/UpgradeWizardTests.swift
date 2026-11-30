// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("UpgradeWizard")
struct UpgradeWizardTests {
    private func plan(software: String = "Paper", change: ServerJarSoftwareChange? = nil) -> ServerJarUpgradePlan {
        ServerJarUpgradePlan(
            planId: "p", serverId: "s", software: software, currentVersion: "1.20.4", targetVersion: "1.21.10",
            downgrade: false, channel: "default", softwareChange: change, fileName: "paper.jar", size: nil,
            checksum: nil, verified: true, requiredJava: nil, serverRunning: false, releaseNotesUrl: nil,
            expiresInSeconds: 600)
    }

    private func canContinue(
        selection: Bool = true, running: Bool = false, working: Bool = false,
        availability: ServerJarVersionAvailability? = .stable, unstable: Bool = false
    ) -> Bool {
        UpgradeWizardRules.canContinue(
            hasSelection: selection, isRunning: running, isWorking: working, availability: availability,
            useUnstable: unstable)
    }

    // MARK: Continue

    @Test func aStableChoiceOnAStoppedServerCanContinue() {
        #expect(canContinue())
    }

    @Test func nothingChosenARunningServerOrWorkInProgressStopsIt() {
        #expect(!canContinue(selection: false))
        #expect(!canContinue(running: true))
        #expect(!canContinue(working: true))
    }

    @Test func anUnstableVersionNeedsConsent() {
        #expect(!canContinue(availability: .unstable(channel: "beta")))
        #expect(canContinue(availability: .unstable(channel: "beta"), unstable: true))
    }

    @Test func anUnavailableOrUnknownVersionCannotContinue() {
        // Typed first: `.none(reason:)` beside an Optional is easy to misread.
        let unavailable = ServerJarVersionAvailability.none(reason: "no build")
        #expect(!canContinue(availability: unavailable))
        #expect(!canContinue(availability: nil))
        #expect(!canContinue(availability: unavailable, unstable: true))
    }

    // MARK: Texts

    @Test func theNewestVersionIsMarked() {
        let latest = ServerJarCandidate(
            version: "1.21.10", newer: true, latest: true, releaseNotesUrl: nil, requiredJavaMajor: 21)
        let older = ServerJarCandidate(
            version: "1.21.4", newer: true, latest: false, releaseNotesUrl: nil, requiredJavaMajor: 21)
        #expect(UpgradeWizardRules.label(latest) == L10n.t("native.upgrade.latestTag", ["version": "1.21.10"]))
        #expect(UpgradeWizardRules.label(older) == "1.21.4")
    }

    @Test func aPlanSummaryShowsTheVersionsAndAnySoftwareChange() {
        #expect(UpgradeWizardRules.summary(plan()) == "1.20.4 → 1.21.10")
        #expect(
            UpgradeWizardRules.summary(plan(change: ServerJarSoftwareChange(from: "Spigot", to: "Paper")))
                == "Spigot 1.20.4 → Paper 1.21.10")
    }

    @Test func aResultSummaryShowsTheSoftwareOnlyWhenItChanged() {
        let same = ServerJarUpgradeResult(
            serverId: "s", previousVersion: "1.20.4", version: "1.21.10", previousSoftware: "Paper", software: "Paper")
        let changed = ServerJarUpgradeResult(
            serverId: "s", previousVersion: "1.20.4", version: "1.21.10", previousSoftware: "Spigot", software: "Paper")
        #expect(UpgradeWizardRules.summary(same) == "1.20.4 → 1.21.10")
        #expect(UpgradeWizardRules.summary(changed) == "Spigot 1.20.4 → Paper 1.21.10")
    }

    @Test func theLatestTagIsTranslatedWithItsVersion() throws {
        let english = try #require(StringCatalog.entries["native.upgrade.latestTag"]?.english)
        #expect(StringCatalog.placeholders(in: english) == ["version"])
    }
}
