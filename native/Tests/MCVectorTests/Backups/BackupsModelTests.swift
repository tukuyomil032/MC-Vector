// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// BackupsModel against the real core. Each test clones the second fixture
/// server, makes its backups there and deletes the clone again, so the fixture
/// servers keep no backups. Serialized: the capture hold is one model value
/// and the clones share the core's catalog code.
@Suite("BackupsModel", .serialized)
@MainActor
struct BackupsModelTests {
    /// Runs `body` on a fresh clone of the second fixture server, then deletes it.
    private func withServer<T>(_ body: (ServerProfile) async throws -> T) async throws -> T {
        _ = try TestCore.dataDirectory()
        let server = try await CoreClient.cloneServer(
            id: TestCore.secondServerID, name: "backups-\(UUID().uuidString.prefix(8))")
        do {
            let result = try await body(server)
            _ = try? await CoreClient.deleteServer(id: server.id)
            return result
        } catch {
            _ = try? await CoreClient.deleteServer(id: server.id)
            throw error
        }
    }

    private func create(
        _ model: BackupsModel, _ name: String?, feedback: FeedbackCenter = FeedbackCenter()
    ) async -> BackupsModel.CreateOutcome {
        await model.create(name: name, compression: 5, stopServer: false, feedback: feedback)
    }

    private func item(_ model: BackupsModel, named name: String) throws -> BackupItem {
        try #require(model.items.first(where: { $0.name == name }), "no backup named \(name)")
    }

    /// A backup record with the given fields and the rest filled in.
    private func record(
        name: String = "a.zip", tags: [String] = [], note: String = "",
        createdAt: String = "2026-01-01T00:00:00.000Z", totalBytes: UInt64 = 1
    ) -> BackupRecord {
        BackupRecord(
            name: name, tags: tags, note: note, backupId: "id-\(name)", serverId: "server", archivePath: name,
            kind: "full", consistency: "consistent", origin: "manual", createdAt: createdAt, fileCount: 1,
            totalBytes: totalBytes, archiveSha256: "", manifestVersion: 1, restoreEligible: true, durationMs: nil)
    }

    // MARK: Items (no core)

    @Test(arguments: [
        ("2026-01-01T00:00:00.000Z", 1_767_225_600.0),
        ("2026-01-01T00:00:00Z", 1_767_225_600.0),
        ("1767225600000", 1_767_225_600.0),
    ])
    func aCreationTimeReadsIsoWithOrWithoutFractionsOrMilliseconds(text: String, seconds: Double) {
        let item = BackupItem(record(createdAt: text))
        #expect(item.date == Date(timeIntervalSince1970: seconds))
        #expect(item.sortDate == Date(timeIntervalSince1970: seconds))
    }

    @Test func anUnreadableCreationTimeHasNoDateAndSortsAsOldest() {
        let item = BackupItem(record(createdAt: "yesterday"))
        #expect(item.date == nil)
        #expect(item.sortDate == Date.distantPast)
    }

    @Test func aRowShowsTheRecordsNameSizeTagsAndNote() {
        let item = BackupItem(record(name: "a.zip", tags: ["survival", "daily"], note: "before raid", totalBytes: 42))
        #expect(item.id == "a.zip")
        #expect(item.name == "a.zip")
        #expect(item.size == 42)
        #expect(item.tags == ["survival", "daily"])
        #expect(item.note == "before raid")
        #expect(item.tagText == "survival, daily")
        #expect(BackupItem(record()).tagText.isEmpty)
    }

    @Test func theDateIsShownInTheAppsLanguage() {
        // Midday UTC: the year is 2026 in every time zone.
        #expect(BackupItem.display(Date(timeIntervalSince1970: 1_767_268_800)).contains("2026"))
    }

    @Test func theSortsAreDateNameAndSizeWithTranslatedTitles() {
        #expect(BackupSort.allCases == [.date, .name, .size])
        #expect(
            BackupSort.allCases.map(\.titleKey)
                == ["native.backups.sort.date", "native.backups.sort.name", "native.backups.sort.size"])
        #expect(BackupSort.size.id == "size")
        for sort in BackupSort.allCases {
            #expect(StringCatalog.entries[sort.titleKey]?.japanese != nil, "\(sort.titleKey)")
        }
    }

    @Test func aNewModelHasNoBackupsAndIsNotBusy() {
        let model = BackupsModel(serverID: "not-loaded")
        #expect(model.load == .loading)
        #expect(model.items.isEmpty)
        #expect(!model.isBusy)
        #expect(model.sort == .date)
        #expect(model.ascending == false)
    }

    // MARK: Catalog

    @Test func aNewServerLoadsWithNoBackups() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            await model.reload()
            #expect(model.load == .loaded)
            #expect(model.items.isEmpty)
        }
    }

    @Test func aServerThatIsNotRegisteredFailsToLoad() async throws {
        _ = try TestCore.dataDirectory()
        let model = BackupsModel(serverID: "no-such-server-\(UUID().uuidString)")
        await model.reload()
        if case .failed = model.load {
            #expect(model.items.isEmpty)
        } else {
            Issue.record("expected a failed load, got \(model.load)")
        }
    }

    // MARK: Create

    @Test func aNamedBackupIsCreatedAndToasts() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            let outcome = await create(model, "  nightly  ", feedback: feedback)
            guard case .done = outcome else {
                Issue.record("expected done, got \(outcome)")
                return
            }
            #expect(model.items.map(\.name) == ["nightly.zip"])
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("backups.toast.created"))
            #expect(!model.isBusy)
            #expect(model.activity == nil)
        }
    }

    @Test(arguments: [nil, "", "   "])
    func aBlankNameGetsTheAutomaticName(name: String?) async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let outcome = await create(model, name)
            guard case .done = outcome else {
                Issue.record("expected done, got \(outcome)")
                return
            }
            #expect(model.items.count == 1)
            #expect(model.items.first?.name.hasPrefix("Backup \(server.name) 2") == true)
            #expect(model.items.first?.name.hasSuffix(".zip") == true)
        }
    }

    /// What the create sheet shows and hands over when its field stays empty.
    @Test func theShownNameIsTheNameOfTheFile() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let shown = CoreClient.manualBackupName(serverName: server.name)
            _ = await create(model, shown)
            #expect(model.items.map(\.name) == [shown])
        }
    }

    @Test func twoUnnamedBackupsOnOneDayAreBothKept() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            _ = await create(model, nil)
            _ = await create(model, nil)
            #expect(model.items.count == 2)
        }
    }

    @Test func aNameAlreadyUsedFailsAndKeepsTheFirstBackup() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "dup")
            let again = await create(model, "dup", feedback: feedback)
            // The core finds the clash right after its first progress event, and
            // the two arrive in either order. The error is shown once either
            // way: by the model when the sheet has closed, else by the sheet.
            guard case .failed(let sheetError) = again else {
                Issue.record("expected a failure, got \(again)")
                return
            }
            #expect((feedback.modal != nil) != (sheetError != nil))
            #expect(model.items.count == 1)
            #expect(!model.isBusy)
        }
    }

    @Test func aSecondBackupWaitsForTheFirstAndTheProgressIsShown() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            model.captureProgressHold = .milliseconds(600)
            async let first = create(model, "first", feedback: feedback)

            for _ in 0..<300 where !model.isBusy {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(model.isBusy)
            #expect(model.activity?.kind == .create)
            #expect(model.activity?.progress == 0.36)

            let second = await create(model, "second", feedback: feedback)
            guard case .failed(let error) = second, error == nil else {
                Issue.record("a backup started while one runs should be refused, got \(second)")
                _ = await first
                return
            }
            guard case .done = await first else {
                Issue.record("the first backup should finish")
                return
            }
            #expect(model.items.map(\.name) == ["first.zip"])
            #expect(!model.isBusy)
        }
    }

    @Test func anEstimateIsTheServerSizeAndNoTimeWithoutHistory() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let folder = try await CoreClient.folderSize(serverID: server.id, relative: "")
            let estimate = await model.estimate()
            #expect(estimate.bytes == folder.bytes)
            #expect((estimate.bytes ?? 0) > 0)
            #expect(estimate.durationMs == nil)
        }
    }

    @Test func aFinishedBackupGivesTheEstimateItsHistory() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            _ = await create(model, "timed")
            let estimate = await model.estimate()
            let expected = CoreClient.estimateBackupDuration(
                targetBytes: estimate.bytes ?? 0, history: model.items.map(\.record))
            #expect(estimate.durationMs != nil)
            #expect(estimate.durationMs == expected?.durationMs)
        }
    }

    @Test func aMissingServerHasNoEstimate() async throws {
        _ = try TestCore.dataDirectory()
        let model = BackupsModel(serverID: "no-such-server-\(UUID().uuidString)")
        let estimate = await model.estimate()
        #expect(estimate.bytes == nil)
        #expect(estimate.durationMs == nil)
    }

    // MARK: Restore

    @Test func restoreBringsBackTheFilesAndToasts() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            let properties = URL(fileURLWithPath: server.path).appendingPathComponent("server.properties")
            let original = try String(contentsOf: properties, encoding: .utf8)
            _ = await create(model, "before")

            try "motd=changed\n".write(to: properties, atomically: true, encoding: .utf8)
            await model.restore(try item(model, named: "before.zip"), feedback: feedback)

            #expect(try String(contentsOf: properties, encoding: .utf8) == original)
            #expect(feedback.toast?.title == L10n.t("backups.toast.restored"))
            #expect(!model.isBusy)
        }
    }

    @Test func restoringABackupThatIsGoneShowsAnError() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "gone")
            let gone = try item(model, named: "gone.zip")
            _ = try await CoreClient.deleteBackup(serverID: server.id, backupName: "gone.zip")

            await model.restore(gone, feedback: feedback)

            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("backups.toast.restoreFailed"))
            #expect(request?.message != nil)
            #expect(!model.isBusy)
        }
    }

    // MARK: Delete

    @Test func deletingOneBackupKeepsTheOthers() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "one")
            _ = await create(model, "two")
            #expect(model.items.count == 2)

            await model.delete(try item(model, named: "one.zip"), feedback: feedback)

            #expect(model.items.map(\.name) == ["two.zip"])
            #expect(feedback.toast?.title == L10n.t("backups.toast.deleted"))
        }
    }

    @Test func deletingABackupThatIsGoneShowsAnError() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "vanished")
            let vanished = try item(model, named: "vanished.zip")
            _ = try await CoreClient.deleteBackup(serverID: server.id, backupName: "vanished.zip")

            await model.delete(vanished, feedback: feedback)

            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("backups.toast.deleteFailed"))
        }
    }

    // MARK: Tags and notes

    @Test func savedTagsAndNoteAreTrimmedAndShownInTheList() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "tagged")

            let error = await model.saveTags(
                try item(model, named: "tagged.zip"), tags: ["  survival ", "", "daily", "daily"],
                note: "  weekly world  ", feedback: feedback)

            #expect(error == nil)
            let saved = try item(model, named: "tagged.zip")
            #expect(saved.tags == ["survival", "daily"])
            #expect(saved.note == "weekly world")
            #expect(saved.tagText == "survival, daily")
            #expect(feedback.toast?.title == L10n.t("backups.toast.tagSaved"))
        }
    }

    @Test func tagsAndNoteCanBeCleared() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "cleared")
            _ = await model.saveTags(
                try item(model, named: "cleared.zip"), tags: ["x"], note: "y", feedback: feedback)

            let error = await model.saveTags(
                try item(model, named: "cleared.zip"), tags: [], note: "", feedback: feedback)

            #expect(error == nil)
            #expect(try item(model, named: "cleared.zip").tags.isEmpty)
            #expect(try item(model, named: "cleared.zip").note.isEmpty)
        }
    }

    @Test func savingTagsForABackupThatIsGoneReturnsTheErrorInstead() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "removed")
            let removed = try item(model, named: "removed.zip")
            _ = try await CoreClient.deleteBackup(serverID: server.id, backupName: "removed.zip")

            let error = await model.saveTags(removed, tags: ["late"], note: "", feedback: feedback)

            #expect(error != nil)
            #expect(feedback.toast == nil)
        }
    }

    // MARK: Search and sort

    @Test func theSearchMatchesNamesTagsAndNotesIgnoringCaseAndSpaces() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let feedback = FeedbackCenter()
            _ = await create(model, "alpha")
            _ = await create(model, "beta")
            _ = await create(model, "gamma")
            _ = await model.saveTags(
                try item(model, named: "beta.zip"), tags: ["Survival"], note: "Before the Nether", feedback: feedback)

            model.search = "  SURVIVAL "
            #expect(model.visible.map(\.name) == ["beta.zip"])
            model.search = "nether"
            #expect(model.visible.map(\.name) == ["beta.zip"])
            model.search = "alpha"
            #expect(model.visible.map(\.name) == ["alpha.zip"])
            model.search = "zzz"
            #expect(model.visible.isEmpty)
            model.search = "   "
            #expect(model.visible.count == 3)
        }
    }

    @Test func theListOpensNewestFirstAndTheSortsOrderIt() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            _ = await create(model, "small")
            // Incompressible bytes, so the second archive is clearly bigger.
            let bulk = Data((0..<200_000).map { _ in UInt8.random(in: 0...255) })
            try bulk.write(to: URL(fileURLWithPath: server.path).appendingPathComponent("bulk.bin"))
            _ = await create(model, "large")

            #expect(model.visible.map(\.name) == ["large.zip", "small.zip"])

            model.setSort(.name, ascending: true)
            #expect(model.visible.map(\.name) == ["large.zip", "small.zip"])
            model.setSort(.name, ascending: false)
            #expect(model.visible.map(\.name) == ["small.zip", "large.zip"])

            model.setSort(.size, ascending: false)
            #expect(model.visible.map(\.name) == ["large.zip", "small.zip"])
            model.setSort(.size, ascending: true)
            #expect(model.visible.map(\.name) == ["small.zip", "large.zip"])

            model.setSort(.date, ascending: true)
            #expect(model.visible.map(\.name) == ["small.zip", "large.zip"])
            #expect(model.sort == .date)
            #expect(model.ascending)
        }
    }
}

/// Creating lists the new backup at once and only then says it is done.
extension BackupsModelTests {
    @Test func aCreatedBackupIsListedFirstWithoutAReload() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            let outcome = await create(model, "listed-first")
            guard case .done = outcome else {
                Issue.record("create did not finish: \(outcome)")
                return
            }
            #expect(model.items.first?.name.hasPrefix("listed-first") == true)
            #expect(model.activity == nil)
        }
    }

    @Test func insertingPutsTheBackupFirstAndReplacesOneOfTheSameName() async throws {
        try await withServer { server in
            let model = BackupsModel(serverID: server.id)
            _ = await create(model, "older")
            _ = await create(model, "newer")
            let older = try item(model, named: model.items.first { $0.name.hasPrefix("older") }?.name ?? "")
            let reordered = BackupsModel.inserting(older, into: model.items)
            #expect(reordered.first?.name == older.name)
            #expect(reordered.count == model.items.count)
        }
    }

    @Test func anActivityStartsOnceItReportsProgressOrAFile() {
        var activity = BackupsModel.Activity(kind: .create, name: "a")
        #expect(!activity.hasStarted)
        activity.currentFile = "world/level.dat"
        #expect(activity.hasStarted)
        activity = BackupsModel.Activity(kind: .create, name: "a", progress: 0.01)
        #expect(activity.hasStarted)
    }
}
