// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

struct OnlinePlayerTrackerTests {
    @Test func tracksServerFormatsAndDeduplicates() {
        var tracker = OnlinePlayerTracker()
        tracker.consume("[12:30:00] [Server thread/INFO]: Steve joined the game")
        tracker.consume("[12:30:01 INFO]: Alex joined the game")
        tracker.consume("[12:30:02] [Server thread/INFO]: Steve joined the game")
        #expect(tracker.count == 2)
        tracker.consume("[12:31:00 INFO]: Steve left the game")
        #expect(tracker.players == ["Alex"])
        tracker.consume("[12:32:00 INFO]: Nobody left the game")
        #expect(tracker.count == 1)
        tracker.reset()
        #expect(tracker.count == 0)
    }

    @Test func readsRealServerLogFormats() {
        var tracker = OnlinePlayerTracker()
        tracker.consume(lines: [
            "[12:30:00] [Server thread/INFO]: Notch joined the game",
            "[12:30:05] [Server thread/INFO] [minecraft/MinecraftServer]: Dinnerbone joined the game",
            "[12:30:09 INFO]: Notch[/127.0.0.1:50000] logged in with entity id 87 at (0.5, 64.0, 0.5)",
            "[12:31:00] [Server thread/INFO]: <Notch> Dinnerbone left the game",
            "[12:31:30] [Server thread/INFO]: Notch left the game",
            "[12:31:31] [Server thread/INFO]: Notch left the game",
        ])
        #expect(tracker.players == ["Dinnerbone"])
        #expect(tracker.count == 1)
    }

    @Test func consumingLinesIsTheSameAsConsumingEachLine() {
        var one = OnlinePlayerTracker()
        var many = OnlinePlayerTracker()
        let lines = [
            "[12:30:00 INFO]: A joined the game", "[12:30:01 INFO]: B joined the game",
            "[12:30:02 INFO]: A left the game",
        ]
        for line in lines { one.consume(line) }
        many.consume(lines: lines)
        #expect(one.players == many.players)
        #expect(one.players == ["B"])
    }

    @Test func ignoresChatAndUntrustedEvents() {
        var tracker = OnlinePlayerTracker()
        tracker.consume(lines: [
            "[12:30:00 INFO]: <Alex> Steve joined the game",
            "[12:30:00] [Server thread/INFO]: <Steve> Alex left the game",
            "Steve joined the game",
            "[12:30:00 WARN]: Steve joined the game",
            "[12:30:00 INFO]: Steve joined the game extra",
        ])
        #expect(tracker.count == 0)
    }
}
