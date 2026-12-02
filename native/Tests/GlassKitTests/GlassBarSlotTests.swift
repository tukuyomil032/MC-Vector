// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassBarSlotTests {
    @Test func actionSlotUsesDefaultsAndRunsItsAction() {
        var calls = 0
        let slot = GlassBarSlot(id: "add", help: "Add") {
            calls += 1
        } label: {
            Image(systemName: "plus")
        }
        #expect(slot.width == 36)
        #expect(slot.help == "Add")
        #expect(slot.isEnabled)
        #expect(!slot.isSpacer)
        #expect(slot.isDropTarget)
        #expect(slot.menu == nil)
        #expect(slot.popover == nil)
        slot.action()
        #expect(calls == 1)
    }

    @Test func spacerUsesClearNonInteractiveDefaults() {
        let spacer = GlassBarSlot.spacer(id: "gap", width: GlassTuning.spaceWidth, help: "Gap", isDropTarget: false)
        #expect(spacer.isSpacer)
        #expect(!spacer.isDropTarget)
        #expect(spacer.width == GlassTuning.spaceWidth)
        #expect(spacer.isEnabled)
        #expect(spacer.menu == nil)
        #expect(spacer.popover == nil)
    }

    @Test func menuAndPopoverVariantsSelectTheirPresentationMechanism() {
        let menu = GlassBarSlot(
            id: "menu", help: "Menu", menu: { Text("Item") }, label: { Image(systemName: "ellipsis") })
        var presented = false
        let binding = Binding(get: { presented }, set: { presented = $0 })
        let popover = GlassBarPopover(isPresented: binding) { Text("Popover") }
        let slot = GlassBarSlot(id: "info", width: 48, help: "Info", isEnabled: false, popover: popover) {
            Image(systemName: "info.circle")
        }
        #expect(menu.menu != nil)
        #expect(menu.popover == nil)
        #expect(slot.menu == nil)
        #expect(slot.popover != nil)
        #expect(!slot.isEnabled)
        slot.action()
        #expect(presented)
    }
}
