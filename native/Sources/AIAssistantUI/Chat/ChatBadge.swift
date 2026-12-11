import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localized generic chat badge accessibility labels; retain generic chat badges and popovers; remove Hydra-specific UI. Not the original Droppy Code.
import AppKit
import SwiftUI

/// A pill in the conversation: a glyph, a title, an
/// optional caption and a chevron, opening its detail in a popover.
/// `needsAttention` means the reader has to do something here: the accent dot
/// wave runs along the badge's top quarter, in the theme's accent, until it is
/// dealt with.
@available(macOS 26, *)
struct ChatBadge<Glyph: View, Detail: View>: View {
    let title: String
    var caption: String? = nil
    var showsChevron = true
    var needsAttention = false
    var isEnabled = true
    @Binding var isPresented: Bool
    @ViewBuilder let glyph: () -> Glyph
    @ViewBuilder let detail: () -> Detail

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var coordinator = BadgePopoverCoordinator()

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            HStack(spacing: 8) {
                glyph()
                    .frame(width: 18, height: 18)
                Text(verbatim: title)
                    .font(.chat(.callout, weight: .medium))
                    .foregroundStyle(Chrome.primaryText.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let caption {
                    Text(verbatim: caption)
                        .font(.chat(.caption))
                        .foregroundStyle(Chrome.secondaryText)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.chat(.caption2, weight: .semibold))
                        .foregroundStyle(Chrome.secondaryText)
                }
            }
            // The whole pill takes the click, padding included.
            .padding(.leading, TimelineMetrics.pillLeading)
            .padding(.trailing, TimelineMetrics.pillTrailing)
            .padding(.vertical, TimelineMetrics.pillVertical)
            .background(
                .tint.opacity(0.1), in: RoundedRectangle(cornerRadius: TimelineMetrics.pillRadius, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .overlay(alignment: .top) {
            if needsAttention {
                GeometryReader { proxy in
                    DotFieldLayerView.Representable(color: Chrome.accentNSColor, animated: !reduceMotion)
                        .scaleEffect(y: -1)
                        .frame(height: proxy.size.height * 0.25)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: TimelineMetrics.pillRadius, style: .continuous))
        .windowRectAnchor { coordinator.setAnchor(windowRect: $0) }
        .onChange(of: isPresented) { _, shown in
            if shown {
                if !coordinator.isShown { coordinator.show(detail().presentedChrome()) }
            } else {
                coordinator.close()
            }
        }
        .onAppear { coordinator.onClose = { isPresented = false } }
        .onDisappear { coordinator.close() }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, 96)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(
            Text(verbatim: needsAttention ? t("native.assistant.chat.needsAttention", "Needs your attention") : ""))
    }
}

@available(macOS 26, *)
extension View {
    /// `detail` as the anchored popover the chat's pills open (see `BadgePopoverCoordinator`),
    /// for a pill that draws itself rather than through `ChatBadge`: it hangs from this
    /// view's window rect with the popover's own animation, growing out of the pill. A
    /// SwiftUI `.popover` on the same pill came in from the top edge instead.
    func badgePopover(isPresented: Binding<Bool>, @ViewBuilder detail: @escaping () -> some View) -> some View {
        modifier(BadgePopoverModifier(isPresented: isPresented, detail: { AnyView(detail()) }))
    }
}

@available(macOS 26, *)
private struct BadgePopoverModifier: ViewModifier {
    @Binding var isPresented: Bool
    let detail: () -> AnyView
    @State private var coordinator = BadgePopoverCoordinator()

    func body(content: Content) -> some View {
        content
            .windowRectAnchor { coordinator.setAnchor(windowRect: $0) }
            .onChange(of: isPresented) { _, shown in
                if shown {
                    if !coordinator.isShown { coordinator.show(detail().presentedChrome()) }
                } else {
                    coordinator.close()
                }
            }
            .onAppear { coordinator.onClose = { isPresented = false } }
            .onDisappear { coordinator.close() }
    }
}

/// The badge's detail as an anchored popover instead of a SwiftUI popover, so
/// the arrow starts on the badge: measured once and frozen (see
/// setFixedContent), it never resizes off the badge while shown.
@available(macOS 26, *)
@MainActor
final class BadgePopoverCoordinator: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private var anchorRect: CGRect?
    private var monitors: [Any] = []
    private weak var shownIn: NSWindow?
    private var shownRect: NSRect = .zero
    var onClose: (() -> Void)?

    override init() {
        super.init()
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
    }

    func setAnchor(windowRect: CGRect) {
        anchorRect = windowRect
    }

    var isShown: Bool { popover.isShown }

    func show<Content: View>(_ content: Content) {
        guard let anchor = anchorRect.flatMap(WindowRectAnchor.target(for:)) else { return }
        // Opened again while the last one is still fading out: that one goes at once.
        if popover.isShown { popover.close() }
        // The content closes the popover itself through the environment (a sheet that
        // answers, a card whose button acts), the way rows in an AppKit popover do.
        let content = content.environment(\.closePopover, { [weak self] in self?.close() })
        var size = NSHostingView(rootView: content).fittingSize
        if size.width <= 0 || size.height <= 0 { size = NSSize(width: 460, height: 320) }
        popover.setFixedContent(content, size: size)
        shownIn = anchor.view.window
        shownRect = anchor.view.convert(anchor.rect, to: nil)
        popover.show(relativeTo: anchor.rect, of: anchor.view, preferredEdge: anchor.view.isFlipped ? .minY : .maxY)
        startMonitors()
    }

    /// Closes on the popover's own animation; `onClose` follows once it has closed (see
    /// `popoverDidClose`), once, whichever way it went.
    func close() {
        guard popover.isShown else { return }
        stopMonitors()
        popover.performClose(nil)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor [weak self] in
            self?.stopMonitors()
            self?.onClose?()
        }
    }

    private func startMonitors() {
        guard monitors.isEmpty else { return }
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: .keyDown,
            handler: { [weak self] event in
                // Escape in the popover or the chat window it hangs from; another window's
                // Escape (Settings, a file picker) is that window's own.
                guard let self, event.keyCode == 53,  // Escape
                    event.window === shownIn || event.window === popover.contentViewController?.view.window
                else { return event }
                close()
                return nil
            })
        {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown],
            handler: { [weak self] event in
                self?.handleMouseDown(event) ?? event
            })
        {
            monitors.append(monitor)
        }
    }

    private func handleMouseDown(_ event: NSEvent) -> NSEvent? {
        guard let window = event.window, let shownIn, window === shownIn else { return event }
        if shownRect.contains(event.locationInWindow) { return event }
        close()
        return event
    }

    private func stopMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
    }
}
