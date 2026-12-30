// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// The controls the setup guide lights, by the views behind them.
@MainActor
final class GuideTargets {
    enum Name: Hashable {
        /// The main window's content.
        case window
        case addServer
    }

    private struct Entry {
        weak var view: NSView?
    }

    private var entries: [Name: Entry] = [:]

    func register(_ view: NSView, as name: Name) { entries[name] = Entry(view: view) }

    func window(of name: Name) -> NSWindow? { entries[name]?.view?.window }

    /// The control's screen frame; nil while it is hidden, or outside its window as in a closed sidebar.
    func frame(of name: Name) -> CGRect? {
        guard let view = entries[name]?.view, let window = view.window, !view.isHiddenOrHasHiddenAncestor else {
            return nil
        }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        return frame.width > 1 && frame.height > 1 && window.frame.contains(frame) ? frame : nil
    }
}

/// Goes behind a control to tell the guide where it is.
struct GuideAnchor: NSViewRepresentable {
    let name: GuideTargets.Name
    let targets: GuideTargets

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        targets.register(view, as: name)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { targets.register(view, as: name) }
}
