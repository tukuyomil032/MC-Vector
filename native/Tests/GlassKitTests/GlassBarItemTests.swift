// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassBarItemTests {
    @Test func itemPreservesIdentityPresentationAndAction() {
        var calls = 0
        let item = GlassBarItem(id: "refresh", title: "Refresh", symbol: "arrow.clockwise") { calls += 1 }
        #expect(item.id == "refresh")
        #expect(item.title == "Refresh")
        #expect(item.symbol == "arrow.clockwise")
        #expect(item.isEnabled)
        #expect(item.popover == nil)
        item.action()
        #expect(calls == 1)
    }

    @Test func disabledItemAndGroupKeepTheirSuppliedValues() {
        let item = GlassBarItem(id: "stop", title: "Stop", symbol: "stop.fill", isEnabled: false)
        let group = GlassBarGroup(id: "controls", items: [item])
        #expect(!item.isEnabled)
        #expect(group.id == "controls")
        #expect(group.items.map(\.id) == ["stop"])
    }

    @Test func popoverRetainsItsBinding() {
        var presented = false
        let binding = Binding(get: { presented }, set: { presented = $0 })
        let popover = GlassBarPopover(isPresented: binding) { Text("Details") }
        popover.isPresented.wrappedValue = true
        #expect(presented)
    }
}
