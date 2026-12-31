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
        spotlight.show(
            SpotlightWindow.Scene(windows: [frame], hole: CGRect(x: 150, y: 760, width: 40, height: 30)), over: parent)
        let overlay = try #require(spotlight.window)
        #expect(overlay.frame == parent.frame)
        #expect(parent.childWindows == [overlay])

        spotlight.dismiss()
        #expect(spotlight.window == nil)
        #expect(parent.childWindows?.isEmpty ?? true)
        #expect(!overlay.isVisible)
    }

    @Test func showingAgainKeepsOneOverlayAndMovesToAnotherWindow() {
        let parent = makeParent()
        let sheet = makeParent()
        let spotlight = SpotlightWindow()
        spotlight.show(SpotlightWindow.Scene(windows: [frame]), over: parent)
        spotlight.show(SpotlightWindow.Scene(windows: [frame.offsetBy(dx: 10, dy: 0)]), over: parent)
        #expect(parent.childWindows?.count == 1)
        #expect(spotlight.window?.frame.minX == 110)
        spotlight.show(SpotlightWindow.Scene(windows: [frame]), over: sheet)
        #expect(parent.childWindows?.isEmpty ?? true)
        #expect(sheet.childWindows?.count == 1)
        spotlight.dismiss()
    }

    @Test func aCardGetsRoomAroundTheWindowsButNotBeyondTheScreen() {
        let card = GuideCardContent(step: .add, canPressStart: true, address: "")
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 900)
        let scene = SpotlightWindow.Scene(windows: [frame], card: card, screen: screen)
        #expect(SpotlightWindow.canvas(for: scene) == screen)
        // A window that is partly off the screen is still dark all over.
        let away = SpotlightWindow.Scene(windows: [frame.offsetBy(dx: 400, dy: 0)], card: card, screen: screen)
        #expect(SpotlightWindow.canvas(for: away) == CGRect(x: 170, y: 0, width: 1130, height: 900))
        #expect(SpotlightWindow.canvas(for: SpotlightWindow.Scene(windows: [frame])) == frame)
    }

    @Test func aToolbarItemThatIsNotThereHasNoFrame() {
        #expect(makeParent().toolbarItemFrame("start") == nil)
    }
}
