// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Darkens one window except for a hole around a control, toolbar and title bar included.
///
/// It is a child window over the whole parent. macOS sends a click on a fully clear pixel
/// to the window below, so the hole works as the real control while the dark part takes
/// every other click.
@MainActor
final class SpotlightWindow {
    private var overlay: NSWindow?
    private weak var parent: NSWindow?
    private var observer: NSObjectProtocol?
    private var target: (@MainActor () -> CGRect?)?

    var window: NSWindow? { overlay }

    /// Lights the control whose screen frame `target` returns. Without a frame nothing is dark.
    func show(over parent: NSWindow, target: @escaping @MainActor () -> CGRect?) {
        dismiss()
        self.parent = parent
        self.target = target
        let overlay = NSWindow(contentRect: parent.frame, styleMask: .borderless, backing: .buffered, defer: false)
        overlay.isReleasedWhenClosed = false
        overlay.isOpaque = false
        overlay.backgroundColor = .clear
        overlay.hasShadow = false
        overlay.animationBehavior = .none
        self.overlay = overlay
        parent.addChildWindow(overlay, ordered: .above)
        observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: parent, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        update()
    }

    /// Follows the control after the layout changed.
    func update() {
        guard let overlay, let parent else { return }
        overlay.setFrame(parent.frame, display: true)
        let hole = target?().map { Self.hole(around: $0, in: parent.frame) }
        overlay.contentView = NSHostingView(rootView: SpotlightView(hole: hole))
    }

    func dismiss() {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if let overlay {
            parent?.removeChildWindow(overlay)
            overlay.orderOut(nil)
        }
        overlay = nil
        target = nil
    }

    /// The hole in the overlay's top-left coordinates, `padding` larger than the control's
    /// screen frame (bottom-left coordinates).
    nonisolated static func hole(around control: CGRect, in window: CGRect, padding: CGFloat = 8) -> CGRect {
        CGRect(
            x: control.minX - window.minX, y: window.maxY - control.maxY,
            width: control.width, height: control.height
        ).insetBy(dx: -padding, dy: -padding)
    }
}

private struct SpotlightView: View {
    let hole: CGRect?

    var body: some View {
        if let hole {
            let shape = RoundedRectangle(cornerRadius: min(hole.height / 2, 18), style: .continuous)
            ZStack {
                SpotlightShade(hole: hole).fill(.black.opacity(0.45), style: FillStyle(eoFill: true))
                shape.stroke(Color.accentColor, lineWidth: 2)
                    .frame(width: hole.width, height: hole.height)
                    .position(x: hole.midX, y: hole.midY)
            }
            .ignoresSafeArea()
        }
    }
}

private struct SpotlightShade: Shape {
    let hole: CGRect

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: 16, style: .continuous)
        path.addPath(Path(roundedRect: hole, cornerRadius: min(hole.height / 2, 18), style: .continuous))
        return path
    }
}

extension NSWindow {
    /// The screen frame of a toolbar item, or nil while it is hidden, removed or in the » menu.
    func toolbarItemFrame(_ id: String) -> CGRect? {
        guard let view = toolbar?.visibleItems?.first(where: { $0.itemIdentifier.rawValue == id })?.view,
            let host = view.window, !view.isHiddenOrHasHiddenAncestor, view.bounds.width > 0
        else { return nil }
        return host.convertToScreen(view.convert(view.bounds, to: nil))
    }
}
