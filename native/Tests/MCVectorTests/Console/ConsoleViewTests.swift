// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import SwiftUI
import Testing

@testable import MCVector

/// The log level names and colors ConsoleView draws (LogLevel extension).
@Suite("ConsoleView")
@MainActor
struct ConsoleViewTests {
    @Test func levelsAreListedMildestFirst() {
        #expect(LogLevel.allInOrder == [.info, .warn, .error, .fatal])
    }

    @Test(arguments: [(LogLevel.info, "INFO"), (.warn, "WARN"), (.error, "ERROR"), (.fatal, "FATAL")])
    func levelNamesAreShownAsTheyAre(level: LogLevel, name: String) {
        #expect(level.name == name)
    }

    @Test func colorsGetStrongerWithTheLevel() {
        #expect(LogLevel.info.color == .secondary)
        #expect(LogLevel.warn.color == .orange)
        #expect(LogLevel.error.color == .red)
        #expect(LogLevel.fatal.color == .red)
    }

    @Test func stepButtonsWorkOnlyWithMatches() {
        #expect(!ConsoleView.canStep([]))
        #expect(ConsoleView.canStep([3]))
    }
}
