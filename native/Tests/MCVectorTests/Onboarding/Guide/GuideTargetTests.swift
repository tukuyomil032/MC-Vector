// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// Where the lit controls are on the screen.
@Suite("Guide targets")
@MainActor
struct GuideTargetTests {
    private func makeWindow(with view: NSView) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 100, y: 200, width: 400, height: 300), styleMask: .borderless, backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(view)
        return window
    }

    @Test func aControlHasItsScreenFrame() {
        let targets = GuideTargets()
        let button = NSView(frame: CGRect(x: 20, y: 10, width: 80, height: 30))
        let window = makeWindow(with: button)
        targets.register(button, as: .addServer)
        #expect(targets.frame(of: .addServer) == CGRect(x: 120, y: 210, width: 80, height: 30))
        #expect(targets.window(of: .addServer) === window)
    }

    @Test func aHiddenOrPushedOutControlHasNone() {
        let targets = GuideTargets()
        #expect(targets.frame(of: .addServer) == nil)
        let button = NSView(frame: CGRect(x: 20, y: 10, width: 80, height: 30))
        let window = makeWindow(with: button)
        targets.register(button, as: .addServer)
        button.isHidden = true
        #expect(targets.frame(of: .addServer) == nil)
        button.isHidden = false
        // As in a sidebar that has slid out.
        button.frame.origin.x = -90
        #expect(targets.frame(of: .addServer) == nil)
        withExtendedLifetime(window) {}
    }

    @Test func aViewThatIsGoneIsForgotten() {
        let targets = GuideTargets()
        autoreleasepool { targets.register(NSView(frame: CGRect(x: 0, y: 0, width: 9, height: 9)), as: .window) }
        #expect(targets.window(of: .window) == nil)
    }
}
