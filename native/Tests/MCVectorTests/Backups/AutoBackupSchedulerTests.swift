// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// AutoBackupScheduler. The messages each tick result produces are checked
/// through `report(for:)`, because posting a Notification Center notification
/// needs a bundled app. The real core tick runs only when no server is due, so
/// no backup is made and nothing is posted. Serialized: the tick reads every
/// server of the shared core.
@Suite("AutoBackupScheduler", .serialized)
@MainActor
struct AutoBackupSchedulerTests {
    private func result(
        _ status: AutomaticBackupTickStatus,
        backup: String? = "backup-1.zip",
        error: String? = nil,
        restartError: String? = nil,
        retentionWarning: Bool = false
    ) -> AutomaticBackupTickResult {
        AutomaticBackupTickResult(
            operationId: UUID().uuidString.lowercased(),
            serverId: "server-1",
            serverName: "Survival",
            status: status,
            backupName: backup,
            catalogWarning: nil,
            retention: nil,
            retentionWarning: retentionWarning
                ? BackupOperationWarning(code: "backup.io", message: "delete failed", retryable: false) : nil,
            error: error,
            restartError: restartError)
    }

    private var createdTitle: String { L10n.t("native.backups.autoCreated", ["name": "Survival"]) }
    private var failedTitle: String { L10n.t("native.backups.autoFailed", ["name": "Survival"]) }
    private var restartTitle: String { L10n.t("backups.toast.serverRestartFailed") }
    private var retentionTitle: String { L10n.t("backups.toast.retentionDeleteFailed") }

    // MARK: Created

    @Test func aCreatedBackupToastsAndPostsItsNameAndReloadsTheServer() {
        let report = AutoBackupScheduler.report(for: result(.created))
        #expect(
            report.messages == [
                .toast(.success, createdTitle),
                .background(title: createdTitle, body: "backup-1.zip"),
            ])
        #expect(report.reloadsServer)
    }

    @Test func aCreatedBackupWithoutANameHasNoBody() {
        let report = AutoBackupScheduler.report(for: result(.created, backup: nil))
        #expect(report.messages.last == .background(title: createdTitle, body: nil))
        #expect(report.reloadsServer)
    }

    @Test func aRestartFailureAfterABackupAddsAWarningAndAPost() {
        let report = AutoBackupScheduler.report(for: result(.created, restartError: "port in use"))
        #expect(
            report.messages == [
                .toast(.success, createdTitle),
                .background(title: createdTitle, body: "backup-1.zip"),
                .toast(.warning, restartTitle),
                .background(title: restartTitle, body: "port in use"),
            ])
        #expect(report.reloadsServer)
    }

    @Test func aRetentionFailureAfterABackupAddsAWarningOnly() {
        let report = AutoBackupScheduler.report(for: result(.created, retentionWarning: true))
        #expect(
            report.messages == [
                .toast(.success, createdTitle),
                .background(title: createdTitle, body: "backup-1.zip"),
                .toast(.warning, retentionTitle),
            ])
        #expect(report.reloadsServer)
    }

    @Test func restartAndRetentionWarningsComeInTheirOrder() {
        let report = AutoBackupScheduler.report(
            for: result(.created, restartError: "no java", retentionWarning: true))
        #expect(report.messages.count == 5)
        #expect(
            Array(report.messages.suffix(2))
                == [.background(title: restartTitle, body: "no java"), .toast(.warning, retentionTitle)])
    }

    // MARK: Failed and skipped

    @Test func aFailedBackupToastsAnErrorAndPostsTheReason() {
        let report = AutoBackupScheduler.report(for: result(.failed, backup: nil, error: "disk full"))
        #expect(
            report.messages == [
                .toast(.error, failedTitle),
                .background(title: failedTitle, body: "disk full"),
            ])
        #expect(!report.reloadsServer)
    }

    @Test func aFailedBackupWithoutAReasonPostsWithoutABody() {
        let report = AutoBackupScheduler.report(for: result(.failed, backup: nil))
        #expect(report.messages.last == .background(title: failedTitle, body: nil))
        #expect(!report.reloadsServer)
    }

    @Test func aFailureIgnoresWarningsThatOnlyApplyToACreatedBackup() {
        let report = AutoBackupScheduler.report(
            for: result(.failed, error: "x", restartError: "y", retentionWarning: true))
        #expect(report.messages.count == 2)
        #expect(!report.reloadsServer)
    }

    @Test func aSkippedServerSaysNothingAndDoesNotReload() {
        let report = AutoBackupScheduler.report(for: result(.skipped, backup: nil, retentionWarning: true))
        #expect(report.messages.isEmpty)
        #expect(!report.reloadsServer)
    }

    // MARK: Scheduler

    @Test func aTickWithNothingDueSaysNothing() async throws {
        _ = try TestCore.dataDirectory()
        let feedback = FeedbackCenter()
        let scheduler = AutoBackupScheduler(feedback: feedback)
        var reloaded: [String] = []
        scheduler.onChange = { reloaded.append($0) }

        await scheduler.tick()

        #expect(reloaded.isEmpty)
        #expect(feedback.toast == nil)
        #expect(feedback.modal == nil)
    }

    @Test func startAndStopCanRepeatWithoutTicking() async throws {
        _ = try TestCore.dataDirectory()
        let feedback = FeedbackCenter()
        let scheduler = AutoBackupScheduler(feedback: feedback)
        // An hour apart, so the loop never ticks during the test.
        scheduler.start(interval: .seconds(3600))
        scheduler.start(interval: .seconds(3600))
        scheduler.stop()
        scheduler.stop()
        scheduler.start(interval: .seconds(3600))
        scheduler.stop()
        #expect(feedback.toast == nil)
    }

    @Test func theCaptureSeamPointsAtTheNewestScheduler() {
        let scheduler = AutoBackupScheduler(feedback: FeedbackCenter())
        #expect(AutoBackupScheduler.captureInstance === scheduler)
    }

    @Test func everyMessageHasJapaneseText() {
        for key in [
            "native.backups.autoCreated", "native.backups.autoFailed", "backups.toast.serverRestartFailed",
            "backups.toast.retentionDeleteFailed",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
