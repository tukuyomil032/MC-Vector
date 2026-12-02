// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

@MainActor
struct MorphingBarTests {
    @Test func initializerRemovesEmptyGroupsAndKeepsOrder() {
        let first = GlassBarGroup(id: "first", items: [GlassBarItem(id: "one", title: "One", symbol: "1.circle")])
        let empty = GlassBarGroup(id: "empty", items: [])
        let last = GlassBarGroup(id: "last", items: [GlassBarItem(id: "two", title: "Two", symbol: "2.circle")])
        let bar = MorphingBar(groups: [first, empty, last])
        #expect(bar.groups.map(\.id) == ["first", "last"])
        #expect(bar.groups.flatMap(\.items).map(\.id) == ["one", "two"])
    }
}
