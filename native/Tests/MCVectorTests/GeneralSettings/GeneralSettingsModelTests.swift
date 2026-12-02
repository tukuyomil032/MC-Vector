// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// GeneralSettingsModel against the real core. Saves change a copy of a fixture
/// server (ServerClone), never the fixture itself.
@Suite("GeneralSettingsModel")
@MainActor
struct GeneralSettingsModelTests {
    private func settings(javaPath: String? = "/java/21") -> ServerSettings {
        ServerSettings(
            serverId: "server-x", serverPath: "/servers/server-x", name: "Lobby", profileName: "profile",
            groupName: "group", software: "Paper", version: "1.21.10", memoryMb: 4096, port: 25570,
            javaPath: javaPath, jvmArgs: "-Xmx4G", autoRestartOnCrash: true, maxAutoRestarts: 5,
            autoRestartDelaySec: 10, autoBackupEnabled: true, autoBackupIntervalMin: 120,
            autoBackupScheduleType: .daily, autoBackupTime: "04:15", autoBackupWeekday: 6,
            autoBackupRetainCount: 7, autoBackupRetainDays: 14, backupRestartAfterSafeBackup: false,
            notifyOnCrash: false, notifyOnStart: true, notifyOnHighCpu: true, notifyHighCpuThreshold: 80)
    }

    /// A model for `clone`, loaded from the core.
    private func loaded(_ clone: ServerProfile) async -> GeneralSettingsModel {
        let model = GeneralSettingsModel(serverID: clone.id)
        await model.reload()
        return model
    }

    // MARK: Draft

    @Test func theUpdateCopiesEveryEditableSetting() {
        #expect(
            GeneralSettingsModel.update(from: settings())
                == ServerSettingsUpdate(
                    name: "Lobby", profileName: "profile", groupName: "group", software: "Paper",
                    version: "1.21.10", memoryMb: 4096, port: 25570, javaPath: "/java/21", jvmArgs: "-Xmx4G",
                    autoRestartOnCrash: true, maxAutoRestarts: 5, autoRestartDelaySec: 10,
                    autoBackupEnabled: true, autoBackupIntervalMin: 120, autoBackupScheduleType: .daily,
                    autoBackupTime: "04:15", autoBackupWeekday: 6, autoBackupRetainCount: 7,
                    autoBackupRetainDays: 14, backupRestartAfterSafeBackup: false, notifyOnCrash: false,
                    notifyOnStart: true, notifyOnHighCpu: true, notifyHighCpuThreshold: 80))
    }

    @Test func anAutomaticJavaStaysAutomaticInTheDraft() {
        #expect(GeneralSettingsModel.update(from: settings(javaPath: nil)).javaPath == nil)
    }

    @Test func aModelThatHasNotLoadedHasNothingToSave() async {
        let model = GeneralSettingsModel(serverID: "not-loaded")
        #expect(model.load == .loading)
        #expect(model.saved == nil)
        #expect(model.draft == nil)
        #expect(!model.isDirty)
        let feedback = FeedbackCenter()
        #expect(await model.save(feedback: feedback) == nil)
        #expect(feedback.toast == nil)
        #expect(feedback.modal == nil)
    }

    @Test func reloadLoadsTheSavedSettingsAndAMatchingDraft() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            #expect(model.load == .loaded)
            let saved = try #require(model.saved)
            #expect(saved.serverId == clone.id)
            #expect(saved.serverPath == clone.path)
            #expect(model.draft == GeneralSettingsModel.update(from: saved))
            #expect(!model.isDirty)
        }
    }

    @Test func reloadOfAServerTheCoreDoesNotKnowFails() async throws {
        _ = try TestCore.dataDirectory()
        let model = GeneralSettingsModel(serverID: UUID().uuidString.lowercased())
        await model.reload()
        guard case .failed(let error) = model.load else {
            Issue.record("expected a failed load, got \(model.load)")
            return
        }
        #expect(error.code == "server_settings.not_found")
        #expect(model.saved == nil)
    }

    @Test func editingTheDraftMakesItDirtyAndDiscardRestoresTheSavedValues() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.name = "Edited"
            #expect(model.isDirty)
            model.discard()
            #expect(model.draft?.name == model.saved?.name)
            #expect(!model.isDirty)
        }
    }

    @Test func discardWithoutSavedSettingsDoesNothing() {
        let model = GeneralSettingsModel(serverID: "discard")
        model.discard()
        #expect(model.draft == nil)
    }

    // MARK: Save

    @Test func aChangeThatNeedsNoRestartSavesWithASuccessToast() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.name = "Renamed"
            let feedback = FeedbackCenter()

            let result = try #require(await model.save(feedback: feedback))
            #expect(!result.restartRequired)
            #expect(result.settings.name == "Renamed")
            #expect(model.saved?.name == "Renamed")
            #expect(!model.isDirty)
            #expect(model.justSaved)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("native.serverSettings.saved"))
        }
    }

    @Test func aChangeToMemoryNeedsARestartAndSaysSo() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.memoryMb = 3072
            let feedback = FeedbackCenter()

            let result = try #require(await model.save(feedback: feedback))
            #expect(result.restartRequired)
            #expect(feedback.toast?.kind == .info)
            #expect(feedback.toast?.title == L10n.t("native.serverSettings.savedRestart"))
        }
    }

    @Test func aChangedPortIsWrittenToServerPropertiesAndNeedsARestart() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.port = 25599

            let result = try #require(await model.save(feedback: FeedbackCenter()))
            #expect(result.restartRequired)
            #expect(result.settings.port == 25599)
            let url = ServerClone.folder(of: clone).appendingPathComponent("server.properties")
            #expect(try String(contentsOf: url, encoding: .utf8).contains("server-port=25599"))
        }
    }

    @Test func aRejectedNameKeepsTheDraftAndShowsTheError() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            let savedName = model.saved?.name
            model.draft?.name = "bad/name"
            let feedback = FeedbackCenter()

            #expect(await model.save(feedback: feedback) == nil)
            #expect(model.saved?.name == savedName)
            #expect(model.isDirty)
            #expect(!model.justSaved)
            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("native.serverSettings.saveFailed"))
        }
    }

    @Test func aJavaPathThatIsNotAJavaExecutableIsRefused() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.javaPath = "/definitely/not/java"
            let feedback = FeedbackCenter()

            #expect(await model.save(feedback: feedback) == nil)
            #expect(model.saved?.javaPath == nil)
            #expect(model.isDirty)
            let request = await FeedbackDriver.error(feedback)
            #expect(request?.title == L10n.t("native.serverSettings.saveFailed"))
        }
    }

    @Test func savingWithoutChangesDoesNothing() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            let feedback = FeedbackCenter()
            #expect(await model.save(feedback: feedback) == nil)
            #expect(feedback.toast == nil)
            #expect(!model.justSaved)
        }
    }

    /// While one save is in flight, a second one does nothing.
    @Test func aSecondSaveWhileOneIsRunningDoesNothing() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.name = "Concurrent"
            let feedback = FeedbackCenter()

            async let first = model.save(feedback: feedback)
            async let second = model.save(feedback: feedback)
            let results = await [first, second]
            #expect(results.compactMap { $0 }.count == 1)
            #expect(model.saved?.name == "Concurrent")
        }
    }

    @Test func justSavedClearsAfterAMoment() async throws {
        try await ServerClone.with { clone in
            let model = await loaded(clone)
            model.draft?.name = "Briefly"
            _ = await model.save(feedback: FeedbackCenter())
            #expect(model.justSaved)
            for _ in 0..<300 where model.justSaved {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(!model.justSaved)
        }
    }
}
