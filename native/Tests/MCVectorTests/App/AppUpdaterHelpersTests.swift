// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("AppUpdater helpers")
struct AppUpdaterHelpersTests {
    @Test func storedChannelsNormalizeToTheSupportedValues() {
        #expect(UpdateChannel(storedValue: "stable") == .stable)
        #expect(UpdateChannel(storedValue: "beta") == .beta)
        #expect(UpdateChannel(storedValue: "") == .stable)
        #expect(UpdateChannel(storedValue: "nightly") == .stable)
        #expect(UpdateChannel(storedValue: nil) == .stable)
    }

    @Test func stableAndBetaMapToTheirSparkleChannels() {
        #expect(UpdateChannel.stable.sparkleAllowedChannels.isEmpty)
        #expect(UpdateChannel.beta.sparkleAllowedChannels == ["beta"])
    }

    @Test func emptySigningKeysDisableTheUpdater() {
        #expect(!AppUpdaterHelpers.hasSigningKey(nil))
        #expect(!AppUpdaterHelpers.hasSigningKey(""))
        #expect(!AppUpdaterHelpers.hasSigningKey(" \n "))
        #expect(AppUpdaterHelpers.hasSigningKey("signed-key"))
    }

    @Test func relativeLastCheckIsAbsentUntilSparkleHasChecked() {
        #expect(AppUpdaterHelpers.relativeLastCheck(date: nil, now: .now) == nil)
    }

    @Test func relativeLastCheckChangesWithTheReferenceTime() {
        let checkedAt = Date(timeIntervalSince1970: 1_000_000)
        let first = AppUpdaterHelpers.relativeLastCheck(
            date: checkedAt,
            now: checkedAt.addingTimeInterval(3_600),
            locale: Locale(identifier: "en")
        )
        let later = AppUpdaterHelpers.relativeLastCheck(
            date: checkedAt,
            now: checkedAt.addingTimeInterval(14_400),
            locale: Locale(identifier: "en")
        )

        #expect(first == "1 hour ago")
        #expect(later == "4 hours ago")
    }
}
