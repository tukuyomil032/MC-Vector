// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVectorCore

/// The plugin calls that never reach the network: the install-failure mapping,
/// the per-software support table, the README sanitizer, the cancel lookup, and
/// refusals for an unknown server. Search, catalog, install-preparation and
/// download calls are not made here: MCVectorTests starts the core in this same
/// process, so those would reach the live catalogs.
@Suite("CoreClient plugins")
struct CoreClientPluginsTests {
    // MARK: Install failure mapping

    @Test(arguments: [
        ("plugin.incompatible", PluginInstallFailure.incompatible),
        ("download.checksum_mismatch", PluginInstallFailure.checksum),
        ("plugin.unverified_blocked", PluginInstallFailure.unverified),
        ("download.too_large", PluginInstallFailure.size),
        ("plugin.destination_rejected", PluginInstallFailure.destination),
        ("plugin.source_rejected", PluginInstallFailure.source),
    ])
    func eachInstallCodeMapsToItsFailure(code: String, expected: PluginInstallFailure) {
        #expect(CoreError(code: code, message: "m", retryable: false).pluginInstallFailure == expected)
    }

    @Test(arguments: ["plugin.catalog_failed", "download.checksum", "", "server.running", "plugin.incompatible "])
    func otherCodesAreNotInstallFailures(code: String) {
        #expect(CoreError(code: code, message: "m", retryable: false).pluginInstallFailure == nil)
    }

    // MARK: Support table

    @Test(arguments: [
        ("Paper", [PluginSource.modrinth, .hangar, .spiget], "plugins", "paper"),
        ("PAPER", [PluginSource.modrinth, .hangar, .spiget], "plugins", "paper"),
        ("Velocity", [PluginSource.modrinth, .hangar, .spiget], "plugins", "velocity"),
        ("Waterfall", [PluginSource.modrinth, .hangar, .spiget], "plugins", "bungeecord"),
        ("Spigot", [PluginSource.modrinth, .spiget], "plugins", "spigot"),
        ("Vanilla", [PluginSource.modrinth, .spiget], "plugins", ""),
        ("Fabric", [PluginSource.modrinth], "mods", "fabric"),
        ("NeoForge", [PluginSource.modrinth], "mods", "neoforge"),
    ])
    func theSupportTableFollowsTheSoftware(
        software: String, sources: [PluginSource], directory: String, loader: String
    ) {
        let support = CoreClient.pluginSupport(software: software)
        #expect(support.sources == sources)
        #expect(support.targetDirectory == directory)
        #expect(support.loader == loader)
    }

    // MARK: README

    @Test func aReadmeIsRenderedAndSanitized() async throws {
        let html = try await CoreClient.pluginReadmeHTML(
            source: .modrinth,
            body: """
                | A | B |
                |---|---|
                | 1 | 2 |

                - [x] done

                <script>alert(1)</script><img src='images/a.png' onerror='boom()'>
                """,
            projectURL: "https://modrinth.com/project/a/")
        #expect(html.contains("<table>"))
        #expect(html.contains("☑ done"))
        #expect(!html.contains("<script"))
        #expect(!html.contains("onerror"))
        #expect(html.contains("https://modrinth.com/project/a/images/a.png"))
    }

    @Test func aSpigetBodyIsDecodedFromBase64AndSanitized() async throws {
        // Spiget sends the body base64 encoded, without padding.
        let encoded = Data("<b>ok</b><script>bad()</script>".utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let html = try await CoreClient.pluginReadmeHTML(
            source: .spiget, body: encoded, projectURL: "https://www.spigotmc.org/resources/1/")
        #expect(html.contains("<b>ok</b>"))
        #expect(!html.contains("bad()"))
    }

    @Test(arguments: ["http://modrinth.com/project/a", "https://user:secret@modrinth.com/project/a", "not a url"])
    func aProjectURLThatIsNotPlainHTTPSIsRejected(projectURL: String) async {
        do {
            _ = try await CoreClient.pluginReadmeHTML(source: .modrinth, body: "x", projectURL: projectURL)
            Issue.record("the README was rendered for \(projectURL)")
        } catch {
            #expect(error.code == "plugin.invalid_request")
        }
    }

    // MARK: Operations

    @Test func cancellingAnUnknownPluginOperationReportsFalse() async {
        #expect(await CoreClient.cancelPluginOperation(operationID: UUID().uuidString.lowercased()) == false)
    }

    /// A token the core never issued, and an unknown server, are refused before any download.
    @Test func installAndBulkOperationsAreIdentifiedAndRefused() async {
        let install = CoreClient.executePluginInstall(token: "never-issued")
        #expect(UUID(uuidString: install.operationID) != nil)
        for await _ in install.progress {}
        await expectRefused { _ = try await install.value() }

        let bulk = CoreClient.bulkUpdatePlugins(serverID: "missing")
        #expect(UUID(uuidString: bulk.operationID) != nil)
        for await _ in bulk.progress {}
        await expectRefused { _ = try await bulk.value() }
    }

    @Test func pluginRequestsForAnUnknownServerAreRefused() async {
        await expectRefused { _ = try await CoreClient.installedPlugins(serverID: "missing") }
        await expectRefused { _ = try await CoreClient.toggleInstalledPlugin(serverID: "missing", fileName: "a.jar") }
        await expectRefused { try await CoreClient.uninstallPlugin(serverID: "missing", fileName: "a.jar") }
    }
}
