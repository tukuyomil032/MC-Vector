// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("PluginInspector")
struct PluginInspectorTests {
    @Test func aRangeShowsTheFirstAndLastVersion() {
        #expect(PluginInspector.supported(["1.20", "1.20.4", "1.21.10"]) == "1.20 – 1.21.10")
    }

    @Test func oneVersionShowsAlone() {
        #expect(PluginInspector.supported(["1.21.10"]) == "1.21.10")
    }

    @Test func noVersionsAreNotAvailable() {
        #expect(PluginInspector.supported([]) == L10n.t("plugins.browser.na"))
    }

    @Test func modsNameTheirLoaderAndPluginsUseTheServers() {
        #expect(PluginInspector.loader(targetDirectory: "mods", loader: "fabric") == "Fabric")
        #expect(PluginInspector.loader(targetDirectory: "mods", loader: "neoforge") == "Neoforge")
        #expect(
            PluginInspector.loader(targetDirectory: "plugins", loader: "paper")
                == L10n.t("plugins.browser.loaderDefault"))
    }

    @Test func datesWithAndWithoutFractionsAreRead() throws {
        let plain = try #require(PluginInspector.parseDate("2026-03-07T12:00:00Z"))
        let fractional = try #require(PluginInspector.parseDate("2026-03-07T12:00:00.250Z"))
        #expect(fractional.timeIntervalSince(plain) == 0.25)
    }

    @Test(arguments: ["", "yesterday", "2026-03-07", "07/03/2026"])
    func otherDatesAreNotRead(text: String) {
        #expect(PluginInspector.parseDate(text) == nil)
    }
}
