// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Counts the times the sidebar opens or closes.
struct SidebarMoves: Equatable {
    /// About as long as AppKit takes to move the sidebar.
    static let duration = 0.35

    private(set) var count = 0
    private var start = -Double.infinity

    /// Takes a change of the collapsed state. During one move the state can go back and forth
    /// (SwiftUI puts its own old value in first), so only the first change counts.
    mutating func changed(at time: Double) {
        guard time - start >= Self.duration else { return }
        start = time
        count += 1
    }
}

/// Tells when the sidebar starts to open or close. `NavigationSplitView`'s own
/// `columnVisibility` changes only after the sidebar has stopped moving (about 0.3 s later),
/// too late for a motion that goes with it. Put it behind the sidebar's content.
struct SidebarCollapseReader: NSViewRepresentable {
    @Binding var moves: SidebarMoves

    func makeNSView(context: Context) -> ReaderView {
        ReaderView { moves.changed(at: ProcessInfo.processInfo.systemUptime) }
    }

    func updateNSView(_ view: ReaderView, context: Context) {}

    final class ReaderView: NSView {
        private let report: () -> Void
        private var observation: NSKeyValueObservation?

        init(report: @escaping () -> Void) {
            self.report = report
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard window != nil, let item = Self.sidebarItem(around: self) else { return }
            observation = item.observe(\.isCollapsed) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.report() }
            }
        }

        /// The sidebar of the split view the view is in, past any split view without one.
        static func sidebarItem(around view: NSView) -> NSSplitViewItem? {
            sequence(first: view, next: \.superview).lazy
                .compactMap { ($0 as? NSSplitView)?.delegate as? NSSplitViewController }
                .compactMap { $0.splitViewItems.first { $0.behavior == .sidebar } }
                .first
        }
    }
}
