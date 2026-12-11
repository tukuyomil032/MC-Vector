// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct AssistantSettingsHubTests {
    @Test func eachCardOpensADifferentPage() {
        let panes = AssistantSettingsHub.entries.map(\.pane)
        #expect(Set(panes).count == panes.count)
        #expect(panes.allSatisfy { $0.sidebarParent == .assistant })
    }

    @Test func cardsHaveTheirOwnSymbols() {
        let symbols = AssistantSettingsHub.entries.map(\.symbol)
        #expect(Set(symbols).count == symbols.count)
    }
}
