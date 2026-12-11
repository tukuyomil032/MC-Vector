// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("AppUpdater")
struct AppUpdaterTests {
    @MainActor
    @Test func emptySigningKeyLeavesUpdaterDisabledWithoutLoadingSharedSettings() {
        let updater = AppUpdater(signingKey: "", storedChannel: nil)

        #expect(!updater.canCheck)
        #expect(!updater.isChecking)
        #expect(!updater.automaticallyChecksForUpdates)
        #expect(updater.lastCheck == nil)
        #expect(updater.channel == .stable)
        #expect(updater.error == nil)
    }

    @MainActor
    @Test func automaticChecksCannotBeChangedWhenSparkleIsUnavailable() {
        let updater = AppUpdater(signingKey: "", storedChannel: nil)

        updater.setAutomaticallyChecksForUpdates(true)

        #expect(!updater.automaticallyChecksForUpdates)
    }
}
