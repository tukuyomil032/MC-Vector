// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("GlobalHotKeys")
@MainActor
struct GlobalHotKeysTests {
    @Test func actionsHaveDistinctNonZeroIDs() {
        #expect(GlobalHotKeys.Action.startStop.rawValue == 1)
        #expect(GlobalHotKeys.Action.restart.rawValue == 2)
        #expect(GlobalHotKeys.Action(rawValue: 0) == nil)
        #expect(GlobalHotKeys.Action(rawValue: 3) == nil)
    }

    @Test func registeringAndReleasingTheHotKeysDoesNotCrash() {
        // Carbon accepts the registration in a test process; deinit releases it.
        var keys: GlobalHotKeys? = GlobalHotKeys { _ in }
        #expect(keys != nil)
        keys = nil
        #expect(keys == nil)
    }
}
