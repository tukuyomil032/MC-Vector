// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import SwiftUI

/// A right-click in a window's toolbar row opens our "Customize Toolbar…",
/// for toolbars whose buttons are our own SwiftUI views.
///
/// Real-click traces showed that a right-click anywhere in the toolbar row
/// (on our buttons too) opens only AppKit's own menu ("Icon and Text", "Icon
/// Only"); a SwiftUI `.contextMenu` there never opens. AppKit builds that menu
/// afresh on every right-click, an item added once it is open is not drawn,
/// and marking the toolbar customizable (so AppKit adds its own item) made the
/// window disappear from captures. So the right-click is taken before AppKit
/// sees it, and our menu is shown instead (as Finder's has the item).
@MainActor
enum ToolbarCustomizeMenu {
    private static var handlers: [ObjectIdentifier: (title: String, action: () -> Void)] = [:]
    private static var monitor: Any?

    /// A right-click in `window`'s toolbar row shows `title`; choosing it runs `action`.
    static func register(_ window: NSWindow, title: String, action: @escaping () -> Void) {
        handlers[ObjectIdentifier(window)] = (title, action)
        installMonitor()
    }

    static func unregister(_ window: NSWindow) {
        handlers[ObjectIdentifier(window)] = nil
    }

    private static func installMonitor() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            nonisolated(unsafe) let unsafeEvent = event
            let taken = MainActor.assumeIsolated { handle(unsafeEvent) }
            return taken ? nil : event
        }
    }

    /// Shows our menu for a right-click (or ⌃-click) in a registered window's
    /// toolbar row; returns whether the event was taken.
    private static func handle(_ event: NSEvent) -> Bool {
        let isContextClick = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
        guard isContextClick, let window = event.window, let handler = handlers[ObjectIdentifier(window)],
            let content = window.contentView,
            // The toolbar row is above the content layout rect, in the titlebar.
            event.locationInWindow.y > window.contentLayoutRect.maxY
        else { return false }
        let menu = NSMenu()
        let item = NSMenuItem(title: handler.title, action: #selector(Target.run), keyEquivalent: "")
        Target.shared.action = handler.action
        item.target = Target.shared
        menu.addItem(item)
        GlassDebug.log("toolbarMenu.open", "window=\(window.windowNumber)")
        NSMenu.popUpContextMenu(menu, with: event, for: content)
        return true
    }

    @MainActor
    private final class Target: NSObject {
        static let shared = Target()
        var action: () -> Void = {}

        @objc func run() { action() }
    }
}

/// Registers the toolbar menu for the window this view is in.
struct ToolbarCustomizeMenuHost: NSViewRepresentable {
    let title: String
    let action: () -> Void

    func makeNSView(context: Context) -> HostView {
        HostView(title: title, action: action)
    }

    func updateNSView(_ view: HostView, context: Context) {
        view.title = title
        view.action = action
        view.register()
    }

    static func dismantleNSView(_ view: HostView, coordinator: ()) {
        if let window = view.window { ToolbarCustomizeMenu.unregister(window) }
    }

    final class HostView: NSView {
        var title: String
        var action: () -> Void

        init(title: String, action: @escaping () -> Void) {
            self.title = title
            self.action = action
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            register()
        }

        func register() {
            guard let window else { return }
            ToolbarCustomizeMenu.register(window, title: title, action: action)
        }
    }
}
