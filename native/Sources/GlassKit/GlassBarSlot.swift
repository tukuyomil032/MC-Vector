// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

#if DEBUG
    import AppKit
#endif

/// One button of a liquid bar.
public struct GlassBarSlot: Identifiable {
    public let id: String
    public var width: CGFloat
    public var help: String
    public var isEnabled: Bool
    public var action: () -> Void
    public var label: AnyView
    /// A pull-down menu the button opens instead of acting.
    public var menu: AnyView?
    /// A popover the button opens instead of acting (attached only while open).
    public var popover: GlassBarPopover?
    /// A space: no glass, only a dashed outline while customizing.
    public var isSpacer = false
    /// False for a piece that only shows where a drop would land (a space a
    /// drop would add), so the pointer over it changes nothing.
    public var isDropTarget = true

    /// A space `width` wide between groups.
    public static func spacer(id: String, width: CGFloat, help: String, isDropTarget: Bool = true) -> GlassBarSlot {
        var slot = GlassBarSlot(id: id, width: width, help: help) { Color.clear }
        slot.isSpacer = true
        slot.isDropTarget = isDropTarget
        return slot
    }

    public init(
        id: String, width: CGFloat = 36, help: String, isEnabled: Bool = true,
        action: @escaping () -> Void = {}, @ViewBuilder label: () -> some View
    ) {
        self.id = id
        self.width = width
        self.help = help
        self.isEnabled = isEnabled
        self.action = action
        self.label = AnyView(label())
    }

    /// A button that opens `menu`.
    public init(
        id: String, width: CGFloat = 36, help: String, isEnabled: Bool = true,
        @ViewBuilder menu: () -> some View, @ViewBuilder label: () -> some View
    ) {
        self.init(id: id, width: width, help: help, isEnabled: isEnabled, label: label)
        self.menu = AnyView(menu())
    }

    /// A button that opens `popover`.
    public init(
        id: String, width: CGFloat = 36, help: String, isEnabled: Bool = true, popover: GlassBarPopover,
        @ViewBuilder label: () -> some View
    ) {
        self.init(
            id: id, width: width, help: help, isEnabled: isEnabled,
            action: { popover.isPresented.wrappedValue.toggle() }, label: label)
        self.popover = popover
    }
}

/// A liquid bar button: acts, opens a pull-down menu, or opens a popover.
struct GlassBarSlotButton: View {
    let slot: GlassBarSlot
    let height: CGFloat

    @Environment(\.glassBarEditing) private var editing

    var body: some View {
        Group {
            if editing != nil {
                // While customizing, buttons are only moved: nothing opens or acts.
                label
            } else if let menu = slot.menu {
                Menu {
                    menu
                } label: {
                    label
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
            } else if let popover = slot.popover, popover.isPresented.wrappedValue {
                // Attached only while open, like every GlassKit popover.
                button.popover(isPresented: popover.isPresented, arrowEdge: .bottom) { popover.content }
            } else {
                button
            }
        }
        #if DEBUG
            .background {
                if GlassDebug.sink != nil {
                    GlassBarSlotRectProbe(id: slot.id)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
        #endif
    }

    private var button: some View {
        Button(action: slot.action) { label }.buttonStyle(.plain)
    }

    private var label: some View {
        slot.label.frame(width: slot.width, height: height).contentShape(Capsule())
    }
}

#if DEBUG
    extension View {
        /// Records this view's screen frame under `id` for real-click captures
        /// (GlassDebug.slotScreenRect), while a glass trace is on.
        public func glassDebugProbe(_ id: String) -> some View {
            background {
                if GlassDebug.sink != nil {
                    GlassBarSlotRectProbe(id: id).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
        }
    }

    @MainActor
    private struct GlassBarSlotRectProbe: NSViewRepresentable {
        let id: String

        func makeNSView(context: Context) -> GlassBarSlotRectProbeView {
            GlassBarSlotRectProbeView(id: id)
        }

        func updateNSView(_ view: GlassBarSlotRectProbeView, context: Context) {
            view.id = id
            view.refreshRect()
        }
    }

    @MainActor
    private final class GlassBarSlotRectProbeView: NSView {
        var id: String

        init(id: String) {
            self.id = id
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            refreshRect()
        }

        override func layout() {
            super.layout()
            refreshRect()
        }

        func refreshRect() {
            guard GlassDebug.sink != nil, window != nil else { return }
            GlassDebug.trackSlotView(self, id: id)
        }
    }
#endif
