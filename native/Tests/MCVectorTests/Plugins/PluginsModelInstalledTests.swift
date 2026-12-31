// SPDX-License-Identifier: GPL-3.0-or-later

import CryptoKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// PluginsModel's installed tab, on a copy of a fixture server (ServerClone)
/// whose plugins folder holds one jar, Essentials.jar. Updates that would need
/// the catalog are not started: the copy has no catalog-origin files.
@Suite("PluginsModel installed")
@MainActor
struct PluginsModelInstalledTests {
    private func project(_ id: String) -> PluginProjectRecord {
        PluginProjectRecord(
            id: id, slug: id, name: "Name \(id)", author: "author", summary: "summary", iconUrl: nil, downloads: 1,
            compatibility: .compatible, projectUrl: "https://example.test/\(id)", source: .modrinth,
            project: .modrinth(projectId: id), supportedVersions: ["1.21.10"])
    }

    @Test func aServerTheCoreDoesNotKnowFailsTheInstalledList() async throws {
        _ = try TestCore.dataDirectory()
        let model = PluginsModel(
            server: Fixtures.server("never-registered-\(UUID().uuidString.lowercased())", software: "Paper"))
        await model.reloadInstalled(checkUpdates: false)
        guard case .failed(let error) = model.installedLoad else {
            Issue.record("expected a failed list, got \(model.installedLoad)")
            return
        }
        #expect(error.code == "plugin.io")
        #expect(model.installed.isEmpty)
    }

    @Test func theInstalledTabListsTheFolderAndFiltersByName() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            await model.reloadInstalled(checkUpdates: false)
            #expect(model.installedLoad == .loaded)
            #expect(model.installed.map(\.plugin.fileName) == ["Essentials.jar"])
            #expect(model.installed.first?.plugin.enabled == true)
            #expect(model.updatable.isEmpty)

            model.installedSearch = "  ESS  "
            #expect(model.visibleInstalled.map(\.plugin.fileName) == ["Essentials.jar"])
            model.installedSearch = "zzz"
            #expect(model.visibleInstalled.isEmpty)
            model.installedSearch = ""
            #expect(model.visibleInstalled.count == 1)
        }
    }

    @Test func checkingForUpdatesWithoutCatalogFilesMakesNoLookup() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            await model.reloadInstalled(checkUpdates: true)
            #expect(!model.checkingUpdates)
            #expect(model.installed.first?.plugin.update == .local)
        }
    }

    @Test func togglingDisablesAndEnablesTheFileAndSaysSo() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            let feedback = FeedbackCenter()
            await model.reloadInstalled(checkUpdates: false)
            let enabled = try #require(model.installed.first)

            await model.toggle(enabled, feedback: feedback)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("plugins.browser.pluginDisabled", ["title": "Essentials"]))
            let disabled = try #require(model.installed.first)
            #expect(disabled.plugin.fileName == "Essentials.jar.disabled")
            #expect(!disabled.plugin.enabled)
            #expect(FileManager.default.fileExists(atPath: model.fileURL(disabled).path))

            await model.toggle(disabled, feedback: feedback)
            #expect(feedback.toast?.title == L10n.t("plugins.browser.pluginEnabled", ["title": "Essentials"]))
            #expect(model.installed.first?.plugin.fileName == "Essentials.jar")
            #expect(model.installed.first?.plugin.enabled == true)
        }
    }

    @Test func aSecondPressWhileTheFileIsRenamedDoesNothing() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            let feedback = FeedbackCenter()
            await model.reloadInstalled(checkUpdates: false)
            let item = try #require(model.installed.first)

            let first = Task { await model.toggle(item, feedback: feedback) }
            while model.toggling.isEmpty { await Task.yield() }
            // The switch is already where it goes.
            #expect(!model.isEnabled(item))
            await model.toggle(item, feedback: feedback)
            await first.value

            #expect(feedback.modal == nil)
            #expect(model.toggling.isEmpty)
            #expect(model.installed.map(\.plugin.fileName) == ["Essentials.jar.disabled"])
            #expect(model.installed.first?.id == item.id)
        }
    }

    @Test func uninstallRemovesTheFileAndSaysSo() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            let feedback = FeedbackCenter()
            await model.reloadInstalled(checkUpdates: false)
            let item = try #require(model.installed.first)
            let file = model.fileURL(item)

            await model.uninstall(item, feedback: feedback)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("plugins.browser.uninstallSuccess", ["title": "Essentials"]))
            #expect(!FileManager.default.fileExists(atPath: file.path))
            #expect(model.installed.isEmpty)
        }
    }

    @Test func aFileGoneFromDiskFailsToggleAndUninstallWithAnError() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            await model.reloadInstalled(checkUpdates: false)
            let item = try #require(model.installed.first)
            try FileManager.default.removeItem(at: model.fileURL(item))
            let feedback = FeedbackCenter()

            await model.toggle(item, feedback: feedback)
            let toggleError = await FeedbackDriver.error(feedback)
            #expect(toggleError?.title == L10n.t("plugins.browser.toggleErrorTitle"))
            #expect(model.installed.isEmpty)

            await model.uninstall(item, feedback: feedback)
            let uninstallError = await FeedbackDriver.error(feedback)
            #expect(uninstallError?.title == L10n.t("plugins.browser.uninstallErrorTitle"))
        }
    }

    /// The core keeps where a file came from in the folder's origin record,
    /// matched by the file's SHA-256. Written here as the install would.
    @Test func anInstalledFileKeepsItsCatalogOriginAndMatchesItsProject() async throws {
        try await ServerClone.with { clone in
            let folder = ServerClone.folder(of: clone).appendingPathComponent("plugins", isDirectory: true)
            let bytes = try Data(contentsOf: folder.appendingPathComponent("Essentials.jar"))
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let origins: [String: Any] = [
                "Essentials.jar": [
                    "origin": [
                        "project": ["provider": "modrinth", "projectId": "essentials-id"],
                        "version": "2.21.2",
                    ],
                    "version_key": "modrinth:essentials-id:v1",
                    "sha256": digest,
                ]
            ]
            let json = try JSONSerialization.data(withJSONObject: origins)
            try json.write(to: folder.appendingPathComponent(".mcvector-plugin-origins.json"))

            let model = PluginsModel(server: clone)
            // Without a check, the update status stays unknown: no catalog lookup.
            await model.reloadInstalled(checkUpdates: false)
            let installed = try #require(model.installed.first)
            #expect(installed.plugin.origin?.project == .modrinth(projectId: "essentials-id"))
            #expect(installed.plugin.origin?.version == "2.21.2")
            #expect(installed.plugin.update == .unknown)
            #expect(installed.updateVersion == nil)
            #expect(model.updatable.isEmpty)

            let same = PluginItem(record: project("essentials-id"))
            #expect(model.installedFile(for: same)?.plugin.fileName == "Essentials.jar")
            #expect(model.installedFile(for: PluginItem(record: project("other"))) == nil)
        }
    }

    @Test func updateAllWithOnlyLocalFilesUpdatesNothingAndSaysSo() async throws {
        try await ServerClone.with { clone in
            let model = PluginsModel(server: clone)
            await model.reloadInstalled(checkUpdates: false)
            let feedback = FeedbackCenter()

            await model.updateAll(feedback: feedback)
            #expect(feedback.toast?.kind == .success)
            #expect(feedback.toast?.title == L10n.t("native.plugins.bulkDone", ["updated": 0, "failed": 0]))
            #expect(model.bulk == nil)
            #expect(model.installed.map(\.plugin.fileName) == ["Essentials.jar"])

            // The run is cleared when it ends, so another can start.
            await model.updateAll(feedback: feedback)
            #expect(feedback.toast?.kind == .success)
        }
    }
}
