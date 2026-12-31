// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("What's new: rules")
struct WhatsNewRulesTests {
    @Test("Reads the two forms a release may have")
    func reads() throws {
        #expect(try #require(AppVersion("0.0.2")).isStable)
        #expect(try #require(AppVersion("0.0.2-beta.5")).isStable == false)
        #expect(AppVersion("0.0.2-beta.5")?.description == "0.0.2-beta.5")
        #expect(AppVersion("10.20.30")?.description == "10.20.30")
    }

    @Test(
        "Anything else is not a version",
        arguments: ["", "v0.0.2", "0.0", "0.0.2-beta", "0.0.2-rc.1", "0.0.2 ", "a.b.c", "99999999999999999999.0.0"])
    func refuses(_ text: String) {
        #expect(AppVersion(text) == nil)
    }

    @Test("A stable version comes after its betas, and numbers are not compared as text")
    func order() {
        let sorted = ["0.0.1", "0.0.2-beta.5", "0.0.2-beta.10", "0.0.2", "0.0.10-beta.1", "0.0.10", "0.1.0", "1.0.0"]
        #expect(sorted.reversed().compactMap(AppVersion.init).sorted().map(\.description) == sorted)
    }

    private func shown(_ current: String, seen: String?, described: [String] = ["0.0.2", "0.0.3"]) throws -> String? {
        WhatsNewRules.version(
            current: try #require(AppVersion(current)), seen: seen.flatMap(AppVersion.init),
            described: described.compactMap(AppVersion.init))?.description
    }

    @Test("An update to a stable version shows its features")
    func updates() throws {
        #expect(try shown("0.0.2", seen: nil) == "0.0.2")
        #expect(try shown("0.0.2", seen: "0.0.2-beta.6") == "0.0.2")
        #expect(try shown("0.0.3", seen: "0.0.2") == "0.0.3")
    }

    @Test("A beta shows none, and none are shown twice")
    func staysAway() throws {
        #expect(try shown("0.0.3-beta.1", seen: nil) == nil)
        #expect(try shown("0.0.3-beta.1", seen: "0.0.2") == nil)
        #expect(try shown("0.0.2", seen: "0.0.2") == nil)
        #expect(try shown("0.0.2", seen: "0.0.3") == nil)
        #expect(try shown("0.0.2", seen: nil, described: []) == nil)
        #expect(try shown("0.0.1", seen: nil) == nil)
    }

    @Test("Who skipped versions sees the newest one they missed")
    func skipped() throws {
        #expect(try shown("0.0.3", seen: "0.0.1") == "0.0.3")
        #expect(try shown("0.0.4", seen: "0.0.1", described: ["0.0.2"]) == "0.0.2")
        #expect(try shown("0.0.4", seen: "0.0.2", described: ["0.0.2"]) == nil)
    }

    @Test("Any trace of an earlier launch means an update")
    func firstInstall() {
        #expect(WhatsNewRules.Traces().isFirstInstall)
        #expect(!WhatsNewRules.Traces(seenVersion: "0.0.2").isFirstInstall)
        #expect(!WhatsNewRules.Traces(tourVersion: 1).isFirstInstall)
        #expect(!WhatsNewRules.Traces(sparkleLaunched: true).isFirstInstall)
        #expect(!WhatsNewRules.Traces(mayHaveServers: true).isFirstInstall)
    }

    @Test("Does not interrupt")
    func moments() {
        #expect(!WhatsNewMoment().isBusy)
        #expect(WhatsNewMoment(hasSheet: true).isBusy)
        #expect(WhatsNewMoment(isTyping: true).isBusy)
        #expect(WhatsNewMoment(isGuided: true).isBusy)
        // Another app is in front: that can change while it waits.
        #expect(!WhatsNewMoment(isInFront: false).isBusy)
    }
}
