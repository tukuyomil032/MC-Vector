// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("CrashRestarts")
struct CrashRestartsTests {
    private let settings = AutoRestart(maxAttempts: 2, delaySeconds: 5)
    private let now = Date(timeIntervalSince1970: 1_000)

    @Test func itGivesUpAfterTheLastAttempt() {
        var restarts = CrashRestarts()
        #expect(restarts.crashed("a", settings: settings, at: now) == .restart(attempt: 1))
        #expect(restarts.crashed("a", settings: settings, at: now) == .restart(attempt: 2))
        #expect(restarts.crashed("a", settings: settings, at: now) == .limitReached)
        #expect(restarts.crashed("b", settings: settings, at: now) == .restart(attempt: 1))
    }

    @Test(arguments: [(59.0, 2), (60.0, 1)])
    func aServerThatRanForAMinuteStartsANewCount(seconds: TimeInterval, attempt: Int) {
        var restarts = CrashRestarts()
        _ = restarts.crashed("a", settings: settings, at: now)
        restarts.cameOnline("a", at: now)
        let crash = now.addingTimeInterval(seconds)
        #expect(restarts.crashed("a", settings: settings, at: crash) == .restart(attempt: attempt))
    }

    @Test func anAskedForStartOrStopStartsANewCount() {
        var restarts = CrashRestarts()
        _ = restarts.crashed("a", settings: settings, at: now)
        restarts.reset("a")
        #expect(restarts.crashed("a", settings: settings, at: now) == .restart(attempt: 1))
    }
}
