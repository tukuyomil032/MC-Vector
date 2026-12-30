// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// Which server the guide starts, and how it reads the log.
@Suite("Setup guide runner")
struct SetupGuideRunnerTests {
    private func lines(_ texts: [String], from id: Int = 1) -> [ServerRuntime.Entry] {
        texts.enumerated().map {
            ServerRuntime.Entry(id: id + $0.offset, text: $0.element, level: .info, isStderr: false)
        }
    }

    private func pick(_ servers: [String], selected: String?, online: Set<String> = []) -> String? {
        SetupGuideRunner.serverToStart(servers, selected: selected) { online.contains($0) ? "online" : "offline" }
    }

    @Test func theSelectedServerIsStartedElseOneThatCanBe() {
        #expect(pick([], selected: nil) == nil)
        #expect(pick(["one", "two"], selected: "two") == "two")
        #expect(pick(["one", "two"], selected: nil) == "one")
        #expect(pick(["one", "two"], selected: "two", online: ["two"]) == "one")
        #expect(pick(["one", "two"], selected: "two", online: ["one", "two"]) == "two")
    }

    @Test func doneIsFoundOnceAndRemembered() {
        var log = GuideLog()
        let before = log.saysDone(lines(["Starting", "Preparing"]))
        let after = log.saysDone(lines(["Starting", "Preparing", "Done (12.3s)! For help"]))
        // The console keeps only the newest lines.
        let later = log.saysDone(lines(["a player joined"], from: 4))
        #expect(!before && after && later)
    }

    @Test func anEarlierRunDoesNotCount() {
        var log = GuideLog()
        let old = lines(["Done (1s)!", "Stopping"])
        log.skip(old)
        let before = log.saysDone(old + lines(["Starting"], from: 3))
        let after = log.saysDone(old + lines(["Starting", "Done (2s)!"], from: 3))
        #expect(!before && after)
    }
}
