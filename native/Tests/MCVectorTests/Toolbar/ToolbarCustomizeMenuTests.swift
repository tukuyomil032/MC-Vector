// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("ToolbarCustomizeMenu")
@MainActor
struct ToolbarCustomizeMenuTests {
    @Test func aRightClickInTheToolbarRowCounts() {
        #expect(
            ToolbarCustomizeMenu.isToolbarContextClick(type: .rightMouseDown, modifiers: [], y: 610, contentTop: 600))
    }

    @Test func aControlClickInTheToolbarRowCounts() {
        #expect(
            ToolbarCustomizeMenu.isToolbarContextClick(
                type: .leftMouseDown, modifiers: .control, y: 610, contentTop: 600))
    }

    @Test func aPlainClickDoesNot() {
        #expect(
            !ToolbarCustomizeMenu.isToolbarContextClick(type: .leftMouseDown, modifiers: [], y: 610, contentTop: 600))
        #expect(
            !ToolbarCustomizeMenu.isToolbarContextClick(
                type: .leftMouseDown, modifiers: .command, y: 610, contentTop: 600))
    }

    @Test func clicksInTheContentDoNot() {
        #expect(
            !ToolbarCustomizeMenu.isToolbarContextClick(type: .rightMouseDown, modifiers: [], y: 600, contentTop: 600))
        #expect(
            !ToolbarCustomizeMenu.isToolbarContextClick(type: .rightMouseDown, modifiers: [], y: 20, contentTop: 600))
    }

    @Test func registeringAWindowGivesItTheTitleAndUnregisteringRemovesIt() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: true)
        #expect(ToolbarCustomizeMenu.registeredTitle(window) == nil)
        ToolbarCustomizeMenu.register(window, title: "Customize Toolbar…") {}
        #expect(ToolbarCustomizeMenu.registeredTitle(window) == "Customize Toolbar…")
        ToolbarCustomizeMenu.register(window, title: "Again") {}
        #expect(ToolbarCustomizeMenu.registeredTitle(window) == "Again")
        ToolbarCustomizeMenu.unregister(window)
        #expect(ToolbarCustomizeMenu.registeredTitle(window) == nil)
    }

    @Test func theHostViewNeverTakesClicks() {
        let host = ToolbarCustomizeMenuHost.HostView(title: "t") {}
        #expect(host.hitTest(.zero) == nil)
    }
}
