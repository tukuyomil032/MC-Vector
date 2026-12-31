// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

/// The window itself is clicked through in VERIFY-whats-new.
@MainActor
@Suite("What's new: coordinator")
struct WhatsNewCoordinatorTests {
    private struct Mac {
        let suite = "whats-new-\(UUID().uuidString)"
        let defaults: UserDefaults
        let media: WhatsNewMedia
        let release: WhatsNewRelease

        init() throws {
            defaults = try #require(UserDefaults(suiteName: suite))
            media = WhatsNewMedia(root: try TestDirectory.make("whats-new"), session: WhatsNewStub.session)
            release = try WhatsNewStub.release(films: ["one"])
        }

        var seen: String? { defaults.string(forKey: WhatsNewRules.seenVersionKey) }

        @MainActor
        func launch(_ version: String?, isAutomated: Bool = false) -> WhatsNewCoordinator {
            WhatsNewCoordinator(
                version: version, releases: [release], media: media, defaults: defaults, isAutomated: isAutomated)
        }

        var hasFilms: Bool { FileManager.default.fileExists(atPath: media.folder(of: release.version).path) }
        func forget() { defaults.removePersistentDomain(forName: suite) }
    }

    private func settle(_ coordinator: WhatsNewCoordinator) async throws {
        for _ in 0..<200 where !coordinator.isSettled { try await Task.sleep(for: .milliseconds(20)) }
        #expect(coordinator.isSettled)
    }

    @Test("Someone new has seen the version they start with, stable or beta")
    func firstInstall() async throws {
        for version in ["0.0.2", "0.0.2-beta.6"] {
            let mac = try Mac()
            defer { mac.forget() }
            let coordinator = mac.launch(version)
            coordinator.prepare(mayHaveServers: false)
            try await settle(coordinator)
            #expect(mac.seen == version)
            #expect(!mac.hasFilms)
        }
    }

    @Test("After an update the films arrive, and are gone once they were seen")
    func update() async throws {
        let mac = try Mac()
        defer { mac.forget() }
        mac.defaults.set(true, forKey: WhatsNewRules.sparkleLaunchedKey)
        let coordinator = mac.launch("0.0.2")
        coordinator.prepare(mayHaveServers: false)
        try await settle(coordinator)
        #expect(mac.hasFilms)
        #expect(mac.seen == nil)
        coordinator.finish()
        #expect(mac.seen == "0.0.2")
        for _ in 0..<100 where mac.hasFilms { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!mac.hasFilms)
    }

    @Test("Going back to an older version is not remembered")
    func downgrade() throws {
        let mac = try Mac()
        defer { mac.forget() }
        mac.defaults.set("0.0.3", forKey: WhatsNewRules.seenVersionKey)
        mac.launch("0.0.2").finish()
        #expect(mac.seen == "0.0.3")
    }

    @Test("Does not open while the person is busy, elsewhere, or after the limit")
    func waits() async throws {
        let mac = try Mac()
        defer { mac.forget() }
        mac.defaults.set("0.0.1", forKey: WhatsNewRules.seenVersionKey)
        for moment in [WhatsNewMoment(isTyping: true), WhatsNewMoment(isInFront: false)] {
            let coordinator = mac.launch("0.0.2")
            coordinator.prepare(mayHaveServers: true)
            try await settle(coordinator)
            var wasAskedForWindow = false
            await coordinator.showWhenReady(
                within: .milliseconds(300),
                over: {
                    wasAskedForWindow = true
                    return nil
                }, moment: { moment })
            #expect(!wasAskedForWindow)
            #expect(mac.seen == "0.0.1")
            #expect(mac.hasFilms)
        }
    }

    @Test("Automated runs and an unreadable version do nothing")
    func staysAway() async throws {
        let mac = try Mac()
        defer { mac.forget() }
        for coordinator in [mac.launch("0.0.2", isAutomated: true), mac.launch("next"), mac.launch(nil)] {
            coordinator.prepare(mayHaveServers: false)
            await coordinator.showWhenReady(within: .milliseconds(100), over: { nil }, moment: { WhatsNewMoment() })
            #expect(mac.seen == nil)
            #expect(!mac.hasFilms)
        }
    }
}
