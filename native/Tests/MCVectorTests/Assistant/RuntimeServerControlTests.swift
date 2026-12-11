// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct RuntimeServerControlTests {
    @Test func onlyAProcessThatIsUpCountsAsRunning() {
        #expect(RuntimeServerControl.isRunning("online"))
        #expect(RuntimeServerControl.isRunning("starting"))
        #expect(RuntimeServerControl.isRunning("restarting"))
        #expect(!RuntimeServerControl.isRunning("offline"))
        #expect(!RuntimeServerControl.isRunning("crashed"))
        #expect(!RuntimeServerControl.isRunning("stopping"))
    }

    @Test func playersAreCountedFromJoinAndLeaveLines() {
        let lines = [
            "[12:00:01] [Server thread/INFO]: Steve joined the game",
            "[12:00:02] [Server thread/INFO]: Alex joined the game",
            "[12:00:03] [Server thread/INFO]: <Steve> Alex joined the game",
            "[12:00:04] [Server thread/INFO]: Alex left the game",
        ]
        #expect(RuntimeServerControl.players(in: lines) == 1)
    }

    @Test func noLinesMeansNobodyOnline() {
        #expect(RuntimeServerControl.players(in: []) == 0)
    }
}
