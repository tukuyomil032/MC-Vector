// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// UpgradeWizardModel. Choosing a version and preparing the plan reach the
/// provider's release lists, so the tests set the loaded list, the Java state
/// and the plan directly (the state `load` and `next` would leave). The
/// backup and the install's refusal run against the core.
@Suite("UpgradeWizardModel")
@MainActor
struct UpgradeWizardModelTests {
    private func candidate(
        _ version: String, newer: Bool = true, latest: Bool = false, java: UInt32? = 21
    ) -> ServerJarCandidate {
        ServerJarCandidate(
            version: version, newer: newer, latest: latest, releaseNotesUrl: nil, requiredJavaMajor: java)
    }

    private func candidates(
        software: String = "Paper", targets: [String] = ["Paper"], _ list: [ServerJarCandidate]
    ) -> ServerJarCandidates {
        ServerJarCandidates(
            serverId: "s", software: software, currentVersion: "1.20.4", targetSoftwareCandidates: targets,
            supported: true, candidates: list)
    }

    /// A wizard whose versions are loaded, with `target` chosen.
    private func loaded(
        software: String = "Paper", currentSoftware: String = "Paper", target: String = "1.21.10",
        downgrade: Bool = false, required: UInt32? = 21
    ) -> UpgradeWizardModel {
        let model = UpgradeWizardModel(serverID: "s")
        model.load = .loaded(
            candidates(targets: [currentSoftware], [candidate(target, newer: !downgrade, latest: true, java: required)])
        )
        model.software = software
        model.target = target
        return model
    }

    private func plan(expiresInSeconds: UInt64 = 600) -> ServerJarUpgradePlan {
        ServerJarUpgradePlan(
            planId: "plan-\(UUID().uuidString.lowercased())", serverId: "s", software: "Paper",
            currentVersion: "1.20.4", targetVersion: "1.21.10", downgrade: false, channel: "default",
            softwareChange: nil, fileName: "paper.jar", size: nil, checksum: nil, verified: true,
            requiredJava: nil, serverRunning: false, releaseNotesUrl: nil, expiresInSeconds: expiresInSeconds)
    }

    // MARK: Versions

    @Test func theCandidatesAndTheSelectionFollowTheLoadedList() {
        let model = UpgradeWizardModel(serverID: "s")
        #expect(model.candidates.isEmpty)
        #expect(model.selected == nil)

        model.load = .loaded(
            candidates([candidate("1.21.10", latest: true), candidate("1.21.4"), candidate("1.20.4", newer: false)]))
        model.target = "1.21.4"
        #expect(model.candidates.map(\.version) == ["1.21.10", "1.21.4", "1.20.4"])
        #expect(model.selected?.version == "1.21.4")
        model.target = "9.9.9"
        #expect(model.selected == nil)

        model.load = .failed(CoreError(code: "server_jar.not_available", message: "m", retryable: false))
        #expect(model.candidates.isEmpty)
    }

    @Test func aVersionOlderThanTheServerIsADowngrade() {
        #expect(loaded(target: "1.20.4", downgrade: true).isDowngrade)
        #expect(!loaded().isDowngrade)
        let model = loaded(target: "1.20.4", downgrade: true)
        model.target = nil
        #expect(!model.isDowngrade)
    }

    @Test func theCurrentSoftwareIsTheFirstOneTheProviderOffers() {
        let model = UpgradeWizardModel(serverID: "s")
        #expect(model.currentSoftware == nil)

        model.load = .loaded(candidates(software: "Spigot", targets: ["Paper", "Spigot"], []))
        #expect(model.currentSoftware == "Paper")

        model.load = .loaded(candidates(software: "Spigot", targets: [], []))
        #expect(model.currentSoftware == "Spigot")
    }

    @Test func aSoftwareChangeIsADifferenceFromTheCurrentSoftware() {
        #expect(!loaded(software: "Paper", currentSoftware: "Paper").isSoftwareChange)
        #expect(loaded(software: "Fabric", currentSoftware: "Paper").isSoftwareChange)

        // Without a loaded list there is no current software to change from.
        let model = UpgradeWizardModel(serverID: "s")
        model.software = "Fabric"
        #expect(!model.isSoftwareChange)
    }

    @Test func aBackupIsRequiredForDowngradesAndSoftwareChangesOnly() {
        #expect(!loaded(software: "Paper", currentSoftware: "Paper").backupRequired)
        #expect(loaded(software: "Paper", currentSoftware: "Paper", target: "1.20.4", downgrade: true).backupRequired)
        #expect(loaded(software: "Fabric", currentSoftware: "Paper").backupRequired)
        #expect(
            loaded(software: "Fabric", currentSoftware: "Paper", target: "1.20.4", downgrade: true).backupRequired)
    }

    // MARK: Java

    @Test func javaIsShortWhenTheConfiguredRuntimeIsOlderOrUnknown() {
        func shortfall(required: UInt32?, configured: UInt32?, satisfied: Bool?) -> UInt32? {
            let model = loaded(required: required)
            model.java = ServerJavaCompatibility(
                serverId: "s", required: nil, configuredPath: nil, configuredMajor: configured,
                configuredVersion: nil, satisfied: satisfied)
            return model.javaShortfall
        }
        // The configured runtime is older than the version needs.
        #expect(shortfall(required: 21, configured: 17, satisfied: false) == 21)
        // Equal or newer is enough.
        #expect(shortfall(required: 21, configured: 21, satisfied: true) == nil)
        #expect(shortfall(required: 21, configured: 25, satisfied: true) == nil)
        // The major is unknown: trust a satisfied check, otherwise the requirement stands.
        #expect(shortfall(required: 21, configured: nil, satisfied: true) == nil)
        #expect(shortfall(required: 21, configured: nil, satisfied: nil) == 21)
        #expect(shortfall(required: 21, configured: nil, satisfied: false) == 21)
        // A version that needs no Java major has no shortfall.
        #expect(shortfall(required: nil, configured: 17, satisfied: false) == nil)

        let model = loaded(required: 21)
        #expect(model.javaShortfall == 21, "no compatibility read yet")
        #expect(UpgradeWizardModel(serverID: "s").javaShortfall == nil)
    }

    // MARK: Busy and cancel

    @Test func aWorkingStateKeepsTheWizardBusy() {
        let model = UpgradeWizardModel(serverID: "s")
        #expect(!model.isWorking)
        model.progress = .some(0.5)
        #expect(model.isWorking)
        model.progress = .some(nil)
        #expect(model.isWorking)
        model.progress = nil
        #expect(!model.isWorking)
        model.javaFixing = .some(nil)
        #expect(model.isWorking)
        model.javaFixing = nil
        model.checkingAvailability = true
        #expect(model.isWorking)
        model.checkingAvailability = false
        #expect(!model.isWorking)
    }

    @Test func anInstallCanBeCancelledUntilTheSwapBegins() {
        let model = UpgradeWizardModel(serverID: "s")
        #expect(model.canCancelInstall)
        for phase in [ServerJarUpgradePhase.download, .verify] {
            model.phase = phase
            #expect(model.canCancelInstall)
        }
        model.phase = .install
        #expect(!model.canCancelInstall)
    }

    @Test func aSecondPressDoesNotInstallAgain() async {
        let model = loaded()
        // Already over: preparing it again fails, which would show as a failure.
        model.plan = plan(expiresInSeconds: 1)
        model.progress = .some(nil)
        await model.runInstall()
        #expect(model.failure == nil)
        #expect(model.progress != nil)
    }

    @Test func cancellingWithNothingRunningChangesNothing() async {
        let model = UpgradeWizardModel(serverID: "s")
        await model.cancelBackup()
        await model.cancelInstall()
        #expect(model.step == .choose)
        #expect(model.failure == nil)
    }

    // MARK: Choose

    @Test func checkingAnAvailabilityNeedsASoftwareAndAVersion() async {
        let model = UpgradeWizardModel(serverID: "s")
        await model.checkAvailability()
        #expect(model.availability == nil)
        #expect(!model.checkingAvailability)

        model.software = "Paper"
        await model.checkAvailability()
        #expect(model.availability == nil)
        #expect(!model.checkingAvailability)
    }

    @Test func nextNeedsAVersionToPrepare() async {
        let model = UpgradeWizardModel(serverID: "s")
        model.software = "Paper"
        await model.next(allowUnstable: false)
        #expect(model.step == .choose)
        #expect(model.plan == nil)
        #expect(model.failure == nil)
        #expect(!model.checkingAvailability)
    }

    @Test func fixingJavaWhileAnotherFixRunsDoesNothing() async {
        let model = UpgradeWizardModel(serverID: "s")
        model.javaFixing = .some(nil)
        let feedback = FeedbackCenter()
        await model.fixJava(21, feedback: feedback)
        #expect(model.javaFixing == .some(nil))
        #expect(feedback.toast == nil)
        #expect(feedback.modal == nil)
        #expect(model.failure == nil)
    }

    @Test func aBackupIsSkippedOnlyWhenNothingRequiresIt() {
        let upgrade = loaded()
        upgrade.skipBackup()
        #expect(upgrade.step == .install)

        let downgrade = loaded(target: "1.20.4", downgrade: true)
        downgrade.skipBackup()
        #expect(downgrade.step == .choose)

        let softwareChange = loaded(software: "Fabric", currentSoftware: "Paper")
        softwareChange.skipBackup()
        #expect(softwareChange.step == .choose)
    }

    @Test func theStepsRunInOrder() {
        #expect(
            [UpgradeWizardModel.Step.choose, .backup, .install, .done].map(\.rawValue) == [0, 1, 2, 3])
    }

    // MARK: Backup

    @Test func aBackupIsMadeBeforeTheInstallStep() async throws {
        try await ServerClone.with { clone in
            let model = UpgradeWizardModel(serverID: clone.id)
            await model.runBackup()
            #expect(model.step == .install)
            #expect(model.failure == nil)
            #expect(model.progress == nil)

            let backups = try await CoreClient.backups(serverID: clone.id)
            #expect(backups.count == 1)
            #expect(backups.first?.name.hasPrefix("before-change-") == true)
        }
    }

    @Test func aBackupOfAServerTheCoreDoesNotKnowFailsInPlace() async throws {
        _ = try TestCore.dataDirectory()
        let model = UpgradeWizardModel(serverID: UUID().uuidString.lowercased())
        await model.runBackup()
        #expect(model.failure != nil)
        #expect(model.step == .choose)
        #expect(model.progress == nil)
    }

    // MARK: Install

    @Test func anInstallWithoutAPlanDoesNothing() async {
        let model = UpgradeWizardModel(serverID: "s")
        await model.runInstall()
        #expect(model.failure == nil)
        #expect(model.progress == nil)
        #expect(model.step == .choose)
    }

    @Test func aPlanTheCoreDoesNotHoldIsReportedInPlace() async throws {
        _ = try TestCore.dataDirectory()
        let model = UpgradeWizardModel(serverID: "s")
        model.plan = plan()
        await model.runInstall()
        #expect(model.failure?.code == "server_jar.plan_expired")
        #expect(model.progress == nil)
        #expect(model.phase == nil)
        #expect(model.step == .choose)
    }

    @Test func anExpiredPlanIsPreparedAgainAndAFailedPrepareStopsTheInstall() async throws {
        _ = try TestCore.dataDirectory()
        let model = UpgradeWizardModel(serverID: "no-such-server-\(UUID().uuidString.lowercased())")
        let expired = plan(expiresInSeconds: 0)
        model.plan = expired
        await model.runInstall()
        #expect(model.failure != nil)
        #expect(model.plan?.planId == expired.planId)
        #expect(model.step == .choose)
        #expect(model.progress == nil)
    }
}
