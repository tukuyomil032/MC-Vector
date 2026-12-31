// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("MainWindowClosing")
struct MainWindowClosingTests {
    @Test func theLastWindowIsTheOneWithNoOtherOpen() {
        #expect(MainWindowClosing.isLast(others: []))
        #expect(MainWindowClosing.isLast(others: [false, false]))
        #expect(!MainWindowClosing.isLast(others: [false, true]))
    }
}
