// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// The icons of the install sheet: from the results, else looked up.
@Suite("Plugin icons")
@MainActor
struct PluginIconsTests {
    private nonisolated static func record(_ id: String, icon: String?) -> PluginProjectRecord {
        PluginProjectRecord(
            id: id, slug: id, name: id, author: "author", summary: "", iconUrl: icon, downloads: 1,
            compatibility: .compatible, projectUrl: "https://example.test/\(id)", source: .modrinth,
            project: .modrinth(projectId: id), supportedVersions: [])
    }

    private func artifact(_ id: String) -> PluginArtifactPreview {
        PluginArtifactPreview(
            id: id, project: .modrinth(projectId: id), title: id, version: "1", fileName: "\(id).jar",
            installedFileName: nil, dependency: false, verified: true, compatibility: .compatible,
            supportedVersions: [])
    }

    private func model(_ lookup: @escaping PluginsModel.ProjectLookup) -> PluginsModel {
        PluginsModel(server: Fixtures.server("icons-test", software: "Paper"), projectRecord: lookup)
    }

    @Test func aResultsIconIsUsedWithoutALookup() async {
        let model = model { project async throws(CoreError) in
            Issue.record("looked up \(project)")
            return Self.record("other", icon: nil)
        }
        model.results = [PluginItem(record: Self.record("a", icon: "https://example.test/a.png"))]
        await model.loadIcons(for: [artifact("a")])
        #expect(model.iconURL(for: .modrinth(projectId: "a")) == "https://example.test/a.png")
        #expect(model.icons.isEmpty)
    }

    @Test func aDependencysIconIsLookedUp() async {
        let model = model { _ async throws(CoreError) in Self.record("b", icon: "https://example.test/b.png") }
        #expect(model.iconURL(for: .modrinth(projectId: "b")) == nil)
        await model.loadIcons(for: [artifact("b")])
        #expect(model.iconURL(for: .modrinth(projectId: "b")) == "https://example.test/b.png")
    }

    @Test func aFailedLookupKeepsTheLetter() async {
        let model = model { _ async throws(CoreError) in
            throw CoreError(code: "plugin.io", message: "offline", retryable: true)
        }
        await model.loadIcons(for: [artifact("c")])
        #expect(model.iconURL(for: .modrinth(projectId: "c")) == nil)
    }
}
