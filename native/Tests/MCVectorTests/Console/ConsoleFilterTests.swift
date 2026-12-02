// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("ConsoleFilter")
@MainActor
struct ConsoleFilterTests {
    private func entry(_ id: Int, _ text: String, _ level: LogLevel = .info) -> ServerRuntime.Entry {
        ServerRuntime.Entry(id: id, text: text, level: level, isStderr: false)
    }

    private var log: [ServerRuntime.Entry] {
        [
            entry(1, "Starting minecraft server"), entry(2, "Can't keep up!", .warn),
            entry(3, "Exception in thread", .error), entry(4, "Server crashed", .fatal),
            entry(5, "Done (3.2s)! For help"),
        ]
    }

    // MARK: Level filter

    @Test func noLevelShowsEveryLine() {
        #expect(ConsoleFilter.visible(log, level: nil).map(\.id) == [1, 2, 3, 4, 5])
    }

    @Test(arguments: [(LogLevel.info, [1, 5]), (.warn, [2]), (.error, [3]), (.fatal, [4])])
    func aLevelShowsOnlyItsLines(level: LogLevel, ids: [Int]) {
        #expect(ConsoleFilter.visible(log, level: level).map(\.id) == ids)
    }

    // MARK: Search

    @Test func anEmptyQueryIsNoSearch() {
        #expect(ConsoleFilter.matcher(query: "", regex: false) == nil)
        #expect(ConsoleFilter.matcher(query: "   ", regex: true) == nil)
    }

    @Test func plainSearchIgnoresCaseAndOuterSpaces() {
        let matcher = ConsoleFilter.matcher(query: "  SERVER ", regex: false)
        #expect(ConsoleFilter.matchIDs(log, matcher: matcher) == [1, 4])
    }

    @Test func plainSearchTreatsRegexCharactersLiterally() {
        let matcher = ConsoleFilter.matcher(query: "(3.2s)", regex: false)
        #expect(ConsoleFilter.matchIDs(log, matcher: matcher) == [5])
    }

    @Test func regexSearchMatchesPatternsIgnoringCase() {
        let matcher = ConsoleFilter.matcher(query: "^(starting|done)", regex: true)
        #expect(ConsoleFilter.matchIDs(log, matcher: matcher) == [1, 5])
    }

    @Test func anInvalidRegexIsAFailureWithNoMatches() {
        let matcher = ConsoleFilter.matcher(query: "([unclosed", regex: true)
        if case .failure = matcher {
        } else {
            Issue.record("expected a failure")
        }
        #expect(ConsoleFilter.matchIDs(log, matcher: matcher).isEmpty)
    }

    @Test func noSearchMatchesNothing() {
        #expect(ConsoleFilter.matchIDs(log, matcher: nil).isEmpty)
    }

    @Test(arguments: [(0, 1, 3, 1), (2, 1, 3, 0), (0, -1, 3, 2), (1, -4, 3, 0), (0, 1, 0, 0), (4, 1, 0, 4)])
    func steppingWrapsAroundTheMatches(current: Int, delta: Int, count: Int, expected: Int) {
        #expect(ConsoleFilter.step(current, by: delta, count: count) == expected)
    }

    // MARK: Pins

    @Test func pinsComeInPinOrderAndSkipLinesNoLongerKept() {
        #expect(ConsoleFilter.pinned(log, ids: [4, 1, 99]).map(\.id) == [4, 1])
    }

    @Test func togglingPinsAndUnpins() {
        var result = ConsoleFilter.togglePin(3, in: [])
        #expect(result.ids == [3])
        #expect(!result.refused)
        result = ConsoleFilter.togglePin(3, in: result.ids)
        #expect(result.ids.isEmpty)
        #expect(!result.refused)
    }

    @Test func aSixthPinIsRefusedButUnpinningStillWorks() {
        let full = [1, 2, 3, 4, 5]
        let refused = ConsoleFilter.togglePin(6, in: full)
        #expect(refused.ids == full)
        #expect(refused.refused)
        let unpinned = ConsoleFilter.togglePin(2, in: full)
        #expect(unpinned.ids == [1, 3, 4, 5])
        #expect(!unpinned.refused)
        #expect(ConsoleFilter.maxPins == 5)
        #expect(ConsoleView.maxPins == 5)
    }

    // MARK: Status line and saving

    @Test func theAddressUsesThePortOrTheDefault() {
        #expect(ConsoleFilter.address(port: 25570) == "localhost:25570")
        #expect(ConsoleFilter.address(port: nil) == "localhost:25565")
    }

    @Test func thePublicAddressShowsOnlyOnItsTurn() {
        let host = "0.tcp.jp.ngrok.io:12345"
        #expect(ConsoleFilter.shownAddress(port: 25570, publicAddress: host, showsPublic: true) == host)
        #expect(ConsoleFilter.shownAddress(port: 25570, publicAddress: host, showsPublic: false) == "localhost:25570")
    }

    @Test func withoutAPublicAddressTheLocalOneStays() {
        #expect(ConsoleFilter.shownAddress(port: 25570, publicAddress: nil, showsPublic: true) == "localhost:25570")
        #expect(ConsoleFilter.shownAddress(port: 25570, publicAddress: "", showsPublic: true) == "localhost:25570")
    }

    @Test func theAddressesTakeThreeSecondTurns() {
        #expect(ConsoleFilter.addressSwap == .seconds(3))
    }

    @Test func memoryShowsOnlyOnceKnown() {
        #expect(ConsoleFilter.memoryText(usedBytes: nil, totalMb: 2048) == nil)
        // The test bundle has no strings, so the key comes back; the values are not lost.
        #expect(ConsoleFilter.memoryText(usedBytes: 512 * 1_048_576, totalMb: 2048) != nil)
    }

    @Test func savedLogsAreOneLineEachWithATrailingNewline() {
        #expect(ConsoleFilter.savedText([entry(1, "a"), entry(2, "b")]) == "a\nb\n")
        #expect(ConsoleFilter.savedText([]) == "\n")
    }
}

@Suite("CommandHistory")
struct CommandHistoryTests {
    @Test func upWithNoHistoryDoesNothing() {
        var history = CommandHistory()
        #expect(history.recall(-1, text: "draft") == nil)
    }

    @Test func downBeforeBrowsingDoesNothing() {
        var history = CommandHistory(items: ["list"])
        #expect(history.recall(1, text: "draft") == nil)
        #expect(history.index == nil)
    }

    @Test func upWalksBackAndStopsAtTheOldest() {
        var history = CommandHistory(items: ["a", "b", "c"])
        #expect(history.recall(-1, text: "") == "c")
        #expect(history.recall(-1, text: "c") == "b")
        #expect(history.recall(-1, text: "b") == "a")
        #expect(history.recall(-1, text: "a") == "a")
        #expect(history.index == 0)
    }

    @Test func downPastTheNewestBringsTheDraftBack() {
        var history = CommandHistory(items: ["a", "b"])
        _ = history.recall(-1, text: "unsent")
        _ = history.recall(-1, text: "b")
        #expect(history.recall(1, text: "a") == "b")
        #expect(history.recall(1, text: "b") == "unsent")
        #expect(history.index == nil)
    }

    @Test func recordingAddsButNotTheSameTwiceInARow() {
        var history = CommandHistory(items: ["say hi"])
        history.record("say hi")
        history.record("list")
        history.record("say hi")
        #expect(history.items == ["say hi", "list", "say hi"])
    }

    @Test func recordingLeavesBrowsingAndForgetsTheDraft() {
        var history = CommandHistory(items: ["a"])
        _ = history.recall(-1, text: "draft")
        history.record("b")
        #expect(history.index == nil)
        #expect(history.draft.isEmpty)
    }

    @Test func historyKeepsTheNewestHundred() {
        var history = CommandHistory(items: (0..<100).map { "cmd \($0)" })
        history.record("new")
        #expect(history.items.count == CommandHistory.max)
        #expect(history.items.first == "cmd 1")
        #expect(history.items.last == "new")
    }
}
