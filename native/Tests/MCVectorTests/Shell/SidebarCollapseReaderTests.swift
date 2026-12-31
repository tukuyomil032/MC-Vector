// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// Finding the sidebar and hearing of its first change, without SwiftUI.
@Suite("SidebarCollapseReader")
@MainActor
struct SidebarCollapseReaderTests {
    private func pane(_ view: NSView = NSView()) -> NSViewController {
        let controller = NSViewController()
        controller.view = view
        return controller
    }

    @Test func aChangeOfTheSidebarIsReportedAtOnce() throws {
        var reports = 0
        let reader = SidebarCollapseReader.ReaderView { reports += 1 }
        let split = NSSplitViewController()
        let content = NSView()
        content.addSubview(reader)
        let sidebar = NSSplitViewItem(sidebarWithViewController: pane(content))
        split.addSplitViewItem(sidebar)
        split.addSplitViewItem(NSSplitViewItem(viewController: pane()))
        let window = NSWindow(contentViewController: split)
        window.isReleasedWhenClosed = false
        defer { window.close() }

        #expect(reports == 0)
        sidebar.isCollapsed = true
        #expect(reports > 0)
    }

    @Test func theStateGoingBackAndForthIsOneMove() {
        var moves = SidebarMoves()
        // As measured when the menu closes the sidebar.
        for time in [10, 10.006, 10.268] { moves.changed(at: time) }
        #expect(moves.count == 1)
        moves.changed(at: 11.5)
        #expect(moves.count == 2)
    }

    @Test func aSplitViewWithoutASidebarIsPassed() {
        let inner = NSSplitViewController()
        let view = NSView()
        inner.addSplitViewItem(NSSplitViewItem(viewController: pane(view)))
        #expect(SidebarCollapseReader.ReaderView.sidebarItem(around: view) == nil)

        let outer = NSSplitViewController()
        let sidebar = NSSplitViewItem(sidebarWithViewController: pane())
        outer.addSplitViewItem(sidebar)
        outer.addSplitViewItem(NSSplitViewItem(viewController: inner))
        let window = NSWindow(contentViewController: outer)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        #expect(SidebarCollapseReader.ReaderView.sidebarItem(around: view) === sidebar)
    }
}
