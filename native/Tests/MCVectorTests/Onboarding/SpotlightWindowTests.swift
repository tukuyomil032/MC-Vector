// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// The dark window that leaves one control lit.
@Suite("Spotlight window")
@MainActor
struct SpotlightWindowTests {
    private let frame = CGRect(x: 100, y: 200, width: 800, height: 600)

    private func makeParent() -> NSWindow {
        let parent = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: true)
        parent.isReleasedWhenClosed = false
        return parent
    }

    @Test func theHoleIsMeasuredFromTheTopLeftWithRoomAround() {
        // 10 pt below the window's top edge and 50 pt from its left one.
        let control = CGRect(x: 150, y: 760, width: 40, height: 30)
        let hole = SpotlightWindow.hole(around: control, in: frame)
        #expect(hole == CGRect(x: 42, y: 2, width: 56, height: 46))
    }

    @Test func theHoleFollowsAWindowOnAScreenLeftOfTheMainOne() {
        let window = CGRect(x: -900, y: -100, width: 800, height: 600)
        let control = CGRect(x: -900, y: 470, width: 20, height: 30)
        let hole = SpotlightWindow.hole(around: control, in: window, padding: 0)
        #expect(hole == CGRect(x: 0, y: 0, width: 20, height: 30))
    }

    @Test func showingCoversTheWholeWindowAndDismissingRemovesIt() throws {
        let parent = makeParent()
        let spotlight = SpotlightWindow()
        spotlight.show(over: parent) { CGRect(x: 150, y: 760, width: 40, height: 30) }
        let overlay = try #require(spotlight.window)
        #expect(overlay.frame == parent.frame)
        #expect(parent.childWindows == [overlay])

        spotlight.dismiss()
        #expect(spotlight.window == nil)
        #expect(parent.childWindows?.isEmpty ?? true)
        #expect(!overlay.isVisible)
    }

    @Test func showingAgainReplacesTheFirstOverlay() {
        let parent = makeParent()
        let spotlight = SpotlightWindow()
        spotlight.show(over: parent) { nil }
        spotlight.show(over: parent) { nil }
        #expect(parent.childWindows?.count == 1)
        spotlight.dismiss()
    }

    @Test func aToolbarItemThatIsNotThereHasNoFrame() {
        #expect(makeParent().toolbarItemFrame("start") == nil)
    }
}
