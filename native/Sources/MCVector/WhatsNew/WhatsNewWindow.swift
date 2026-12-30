// SPDX-License-Identifier: GPL-3.0-or-later AND MIT
//
// Modified by MC-Vector: this is TourKitWindowController of TourKit 1.0.0
// (https://github.com/rampatra/TourKit), Copyright (c) 2026 Ram Patra, MIT License; the license
// is in Resources/ThirdPartyNotices.txt. The window belongs to the app's main window instead of
// floating over every app, and it fades in and out.

import AppKit
import GlassKit
import SwiftUI

/// Shows the new features in a window of their own: only the card, without a title bar. It can be
/// dragged by any part of it.
@MainActor
final class WhatsNewWindow {
    private final class CardWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var canBecomeMain: Bool { false }
    }

    static let identifier = NSUserInterfaceItemIdentifier("whatsNew")
    private(set) var window: NSWindow?
    private var onClose: (() -> Void)?

    /// `onClose` runs once, however the person closes it.
    func present(
        version: String, items: [WhatsNewItem], changes: URL?, over parent: NSWindow?,
        onClose: @escaping () -> Void = {}
    ) {
        guard window == nil, !items.isEmpty else { return }
        self.onClose = onClose
        let size = Self.size(version: version, items: items, changes: changes)
        let hosting = NSHostingView(
            rootView: WhatsNewCard(version: version, items: items, changes: changes) { [weak self] in self?.close() }
                .frame(height: size.height))
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = CardWindow(
            contentRect: hosting.frame, styleMask: [.borderless, .fullSizeContentView], backing: .buffered, defer: false
        )
        window.title = L10n.t("whatsNew.heading", ["version": version])
        window.identifier = Self.identifier
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        let origin = Self.origin(
            size: size, over: parent?.frame, on: (parent?.screen ?? NSScreen.main)?.visibleFrame ?? .zero)
        window.setFrameOrigin(origin)
        self.window = window

        window.alphaValue = 0
        if !Motion.isReduced { window.setFrameOrigin(NSPoint(x: origin.x, y: origin.y - 14)) }
        parent?.addChildWindow(window, ordered: .above)
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.isReduced ? 0.15 : 0.38
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrameOrigin(origin)
        }
    }

    func close() {
        guard let window else { return }
        self.window = nil
        let closed = onClose
        onClose = nil
        let parent = window.parent
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                parent?.removeChildWindow(window)
                window.close()
                // Stops the recording.
                window.contentView = nil
                parent?.makeKeyAndOrderFront(nil)
                closed?()
            }
        }
    }

    /// Every page fits: the words of the longest one decide the height.
    static func size(version: String, items: [WhatsNewItem], changes: URL?) -> NSSize {
        let words = items.enumerated().map { index, item in
            NSHostingView(
                rootView: WhatsNewPanel(
                    version: version, item: item, isLast: index == items.count - 1, changes: changes)
            ).fittingSize.height
        }
        return NSSize(width: WhatsNewCard.width, height: WhatsNewCard.filmHeight + (words.max() ?? 0).rounded(.up))
    }

    /// In the middle of the main window, but never beyond the screen's edges.
    static func origin(size: NSSize, over parent: NSRect?, on screen: NSRect) -> NSPoint {
        let around = parent ?? screen
        let wanted = NSPoint(x: around.midX - size.width / 2, y: around.midY - size.height / 2)
        return NSPoint(
            x: max(screen.minX, min(wanted.x, screen.maxX - size.width)).rounded(),
            // The top, with its buttons, matters more than the bottom.
            y: min(max(screen.minY, wanted.y), screen.maxY - size.height).rounded())
    }
}
