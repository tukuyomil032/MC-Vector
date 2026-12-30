// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

/// The backup calls that never reach the network or write: the duration estimate
/// (pure), the cancel lookups, and a refusal for an unknown server. MCVectorTests
/// starts the core in this same process, so other backup calls are not made here.
@Suite("CoreClient backups")
struct CoreClientBackupsTests {
    /// A record with the fields the duration estimate reads; the rest are placeholders.
    private func record(bytes: UInt64, durationMs: UInt64?) -> BackupRecord {
        BackupRecord(
            name: "backup.zip", tags: [], note: "", backupId: UUID().uuidString.lowercased(), serverId: "s",
            archivePath: "/backups/backup.zip", kind: "full", consistency: "stopped", origin: "manual",
            createdAt: "2026-01-01T00:00:00.000Z", fileCount: 1, totalBytes: bytes, archiveSha256: "",
            manifestVersion: 1, restoreEligible: true, durationMs: durationMs)
    }

    // MARK: Name

    @Test func theAutomaticNameHasTheServerAndTheTimeToTheMillisecond() {
        let name = CoreClient.manualBackupName(serverName: "Lobby/1")
        #expect(name.wholeMatch(of: /Backup Lobby-1 \d{4}(-\d{2}){5}-\d{3}\.zip/) != nil)
    }

    // MARK: Duration estimate

    @Test func anEstimateNeedsAUsableSample() {
        #expect(CoreClient.estimateBackupDuration(targetBytes: 1000, history: []) == nil)
        // No duration, a zero duration, and a zero size are all unusable.
        let unusable = [
            record(bytes: 1000, durationMs: nil), record(bytes: 1000, durationMs: 0),
            record(bytes: 0, durationMs: 100),
        ]
        #expect(CoreClient.estimateBackupDuration(targetBytes: 1000, history: unusable) == nil)
    }

    @Test func theMedianThroughputSetsTheEstimate() {
        // Throughputs 10, 30 and 20 bytes per millisecond: the median is 20.
        let history = [
            record(bytes: 1000, durationMs: 100), record(bytes: 3000, durationMs: 100),
            record(bytes: 2000, durationMs: 100),
        ]
        #expect(
            CoreClient.estimateBackupDuration(targetBytes: 1000, history: history)
                == BackupEstimate(sizeBytes: 1000, durationMs: 50))
    }

    @Test func anEvenCountAveragesTheTwoMiddleThroughputs() {
        // Throughputs 10, 20, 30 and 40: the middle pair averages to 25.
        let history = [
            record(bytes: 1000, durationMs: 100), record(bytes: 2000, durationMs: 100),
            record(bytes: 3000, durationMs: 100), record(bytes: 4000, durationMs: 100),
        ]
        #expect(
            CoreClient.estimateBackupDuration(targetBytes: 2500, history: history)
                == BackupEstimate(sizeBytes: 2500, durationMs: 100))
    }

    @Test func onlyTheFirstFiveUsableSamplesCount() {
        // Three unusable records come first and do not count. The usable five have
        // throughputs 10, 10, 10, 30, 30 (median 10); the sixth, 1000, is ignored.
        let history = [
            record(bytes: 1000, durationMs: nil), record(bytes: 1000, durationMs: 0),
            record(bytes: 0, durationMs: 100),
            record(bytes: 1000, durationMs: 100), record(bytes: 1000, durationMs: 100),
            record(bytes: 1000, durationMs: 100), record(bytes: 3000, durationMs: 100),
            record(bytes: 3000, durationMs: 100), record(bytes: 1000, durationMs: 1),
        ]
        #expect(
            CoreClient.estimateBackupDuration(targetBytes: 1000, history: history)
                == BackupEstimate(sizeBytes: 1000, durationMs: 100))
    }

    @Test func aZeroTargetEstimatesZero() {
        let history = [record(bytes: 1000, durationMs: 100)]
        #expect(
            CoreClient.estimateBackupDuration(targetBytes: 0, history: history)
                == BackupEstimate(sizeBytes: 0, durationMs: 0))
    }

    // MARK: Cancel

    @Test func cancellingAnUnknownOperationReportsFalse() async {
        #expect(await CoreClient.cancelBackup(operationID: UUID().uuidString.lowercased()) == false)
        // An ID that is not a UUID is refused the same way.
        #expect(await CoreClient.cancelBackup(operationID: "not-a-uuid") == false)
    }

    // MARK: Refusals

    /// A backup for an unknown server is refused, and its progress stream still ends.
    @Test func aBackupForAnUnknownServerIsRefusedAndItsStreamEnds() async {
        let operation = CoreClient.createBackup(serverID: "missing", backupName: "before-test.zip")
        #expect(UUID(uuidString: operation.operationID) != nil)
        #expect(operation.operationID == operation.operationID.lowercased())
        for await _ in operation.progress {}
        await expectRefused { _ = try await operation.value() }
    }
}
