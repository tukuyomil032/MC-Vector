// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("ProxyView")
@MainActor
struct ProxyViewTests {
    @Test func aBackendShowsItsSoftwareVersionAndPort() {
        let server = Fixtures.server("a", software: "Paper", version: "1.21.10", port: 25565)
        #expect(
            ProxyView.detail(server)
                == L10n.t("proxySetup.backendDetail", ["software": "Paper", "version": "1.21.10", "port": "25565"]))
    }

    @Test func aBackendWithoutAPortShowsADash() {
        let server = Fixtures.server("a", port: nil)
        #expect(
            ProxyView.detail(server)
                == L10n.t("proxySetup.backendDetail", ["software": "Paper", "version": "1.21.10", "port": "-"]))
    }

    // MARK: Lines

    @Test func oneTileCentredOnTheProxyIsStraightAcross() {
        #expect(ProxyConnectors.targetYs(rows: 1, connected: [0], height: 200) == [100])
    }

    @Test func linesAimAtTheCentreOfEachConnectedTile() {
        // Four tiles 64 tall with 10 between: the column is 286 tall, centred
        // in 300, so it starts at 7; tile centres are 32 and 32 + 2 × 74 below.
        let ys = ProxyConnectors.targetYs(rows: 4, connected: [0, 2], height: 300)
        #expect(ys == [39, 187])
    }

    @Test func rowsOutsideTheColumnGetNoLine() {
        #expect(ProxyConnectors.targetYs(rows: 2, connected: [-1, 2, 5], height: 200).isEmpty)
    }

    @Test func noConnectionsDrawNoLines() {
        #expect(ProxyConnectors.targetYs(rows: 3, connected: [], height: 300).isEmpty)
    }

    // MARK: Texts

    @Test func everyProgramHasANoteAndARealSymbol() {
        for software in ProxySoftware.allCases {
            #expect(StringCatalog.entries[software.noteKey]?.japanese != nil, "\(software.noteKey)")
            #expect(NSImage(systemSymbolName: software.symbol, accessibilityDescription: nil) != nil)
        }
    }

    @Test func theScreenTextsAreTranslated() {
        for key in [
            "proxySetup.dialogTitle", "proxySetup.proxyPort", "proxySetup.portHint", "proxySetup.noBackendServers",
            "proxySetup.building", "proxySetup.buildNetwork", "proxySetup.viewHelp", "proxySetup.players",
            "proxySetup.summary", "proxySetup.pickHint", "proxySetup.connect", "proxySetup.disconnect",
            "proxySetup.portUnavailable", "proxy.settingsUpdated", "proxy.configError",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
