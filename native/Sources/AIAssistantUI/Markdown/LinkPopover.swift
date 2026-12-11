import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localize link popover actions; remove Hydra mentions, delegation and merge actions; retain Markdown rendering and streaming. Not the original Droppy Code.
import AppKit
import SwiftUI

/// The popover a link in the chat opens on a right-click, in place of the system's text menu:
/// the house rows, under the link. A merge or pull request link gets "Merge" first, wearing
/// the forge's favicon; every link gets Open Link and Copy Link. One popover serves every
/// link paragraph; opening it on another link moves it there.
@available(macOS 26, *)
@MainActor
final class LinkPopover: NSObject, NSPopoverDelegate {
    static let shared = LinkPopover()

    private let popover = NSPopover()
    private var escapeMonitor: Any?

    /// One box for the popover's life, so the rows in it never see a new one.
    private lazy var closeBox = PopoverCloseBox { [weak self] in self?.close() }

    private override init() {
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// Opens under `rect` (in `view`'s coordinates), the link's own bounds, so the arrow
    /// points at the words that were clicked.
    func show(url: URL, relativeTo rect: NSRect, of view: NSView) {
        if popover.isShown { popover.close() }
        let content = LinkPopoverContent(url: url)
            .environment(\.closePopoverBox, closeBox)
        var size = NSHostingView(rootView: content).intrinsicContentSize
        if size.width <= 0 || size.height <= 0 { size = NSSize(width: 220, height: 110) }
        popover.setFixedContent(content, size: size)
        // `.minY` is below the words in the flipped text view.
        popover.show(relativeTo: rect, of: view, preferredEdge: .minY)
        startEscapeMonitor()
    }

    func close() {
        stopEscapeMonitor()
        if popover.isShown { popover.performClose(nil) }
    }

    func popoverDidClose(_ notification: Notification) {
        stopEscapeMonitor()
    }

    /// Escape closes it like a menu; the rows take no focus, so the popover never sees the key itself.
    private func startEscapeMonitor() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            self?.close()
            return nil
        }
    }

    private func stopEscapeMonitor() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }
}

@available(macOS 26, *)
private struct LinkPopoverContent: View {
    let url: URL
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverItem(t("native.assistant.markdown.openLink", "Open Link"), symbol: "safari") {
                MarkdownLinkOpener.open(url)
            }
            PopoverItem(t("native.assistant.markdown.copyLink", "Copy Link"), symbol: "link") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            }
        }
        .padding(6)
        .frame(width: 220, alignment: .leading)
    }
}
