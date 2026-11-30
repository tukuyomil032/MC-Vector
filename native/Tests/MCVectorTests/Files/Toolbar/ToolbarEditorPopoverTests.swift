// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

@Suite("ToolbarEditorPopover")
struct ToolbarEditorPopoverTests {
    @Test func aClickInThePopoverKeepsItOpen() {
        #expect(ToolbarEditorPopoverRules.click(inPopover: true, inParent: false, y: 0, contentTop: 600) == .inside)
    }

    @Test func aClickInTheToolbarRowKeepsItOpenForDragsBack() {
        #expect(
            ToolbarEditorPopoverRules.click(inPopover: false, inParent: true, y: 620, contentTop: 600) == .toolbarBand)
    }

    @Test func aClickInTheContentClosesIt() {
        #expect(ToolbarEditorPopoverRules.click(inPopover: false, inParent: true, y: 600, contentTop: 600) == .outside)
        #expect(ToolbarEditorPopoverRules.click(inPopover: false, inParent: true, y: 40, contentTop: 600) == .outside)
    }

    @Test func aClickInAnotherWindowClosesItEvenHighUp() {
        #expect(
            ToolbarEditorPopoverRules.click(inPopover: false, inParent: false, y: 900, contentTop: 600) == .outside)
    }

    @Test func escapeInOurWindowsClosesIt() {
        #expect(ToolbarEditorPopoverRules.closesOnKey(53, inOurWindows: true))
        #expect(!ToolbarEditorPopoverRules.closesOnKey(53, inOurWindows: false))
        #expect(!ToolbarEditorPopoverRules.closesOnKey(36, inOurWindows: true))
    }

    @Test func theArrowPointsAtTheMiddleJustUnderTheToolbar() {
        let frame = ToolbarEditorPopoverRules.anchorFrame(centerX: 500, layoutTop: 650)
        #expect(frame == NSRect(x: 499.5, y: 649, width: 1, height: 1))
        #expect(frame.midX == 500)
        #expect(frame.maxY == 650)
    }
}
