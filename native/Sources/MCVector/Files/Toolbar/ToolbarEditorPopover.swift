// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import SwiftUI

extension View {
    /// Shows an AppKit popover anchored below the window's toolbar area.
    func toolbarEditorPopover(
        isPresented: Binding<Bool>,
        @ViewBuilder editor: @escaping () -> some View
    ) -> some View {
        background {
            ToolbarEditorPopoverHost(isPresented: isPresented, editor: editor())
                .frame(width: 0, height: 0)
        }
    }
}

/// When the editor popover closes, and where its arrow points.
enum ToolbarEditorPopoverRules {
    enum Click: Equatable {
        /// In the popover itself.
        case inside
        /// In the parent window's toolbar row: a drag back to the palette starts there.
        case toolbarBand
        /// Anywhere else: the editor closes.
        case outside
    }

    static func click(inPopover: Bool, inParent: Bool, y pointY: CGFloat, contentTop: CGFloat) -> Click {
        if inPopover { return .inside }
        if inParent, pointY > contentTop { return .toolbarBand }
        return .outside
    }

    /// Esc (key code 53) in the parent window or the popover closes it.
    static func closesOnKey(_ keyCode: UInt16, inOurWindows: Bool) -> Bool {
        keyCode == 53 && inOurWindows
    }

    /// A 1×1 point under the toolbar, in the middle of the content, in
    /// window coordinates.
    static func anchorFrame(centerX: CGFloat, layoutTop: CGFloat) -> NSRect {
        NSRect(x: centerX - 0.5, y: layoutTop - 1, width: 1, height: 1)
    }
}

@MainActor
private struct ToolbarEditorPopoverHost<Editor: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    let editor: Editor

    func makeCoordinator() -> Coordinator {
        Coordinator(editor: editor, isPresented: $isPresented)
    }

    func makeNSView(context: Context) -> FlippedPopoverAnchorView {
        let view = FlippedPopoverAnchorView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ nsView: FlippedPopoverAnchorView, context: Context) {
        context.coordinator.update(editor: editor, isPresented: $isPresented, anchorView: nsView)
    }

    static func dismantleNSView(_ nsView: FlippedPopoverAnchorView, coordinator: Coordinator) {
        nsView.windowDidChange = nil
        coordinator.tearDown()
    }

    @MainActor
    fileprivate final class Coordinator: NSObject, NSPopoverDelegate {
        private let popover = NSPopover()
        private let hostingController: NSHostingController<AnyView>
        private var isPresented: Binding<Bool>
        private weak var anchorView: FlippedPopoverAnchorView?
        private weak var parentWindow: NSWindow?
        private var positioningView: FlippedPopoverPositioningView?
        private var parentWindowCloseObserver: NSObjectProtocol?
        private var eventMonitors: [Any] = []
        private var isTearingDown = false

        init(editor: Editor, isPresented: Binding<Bool>) {
            hostingController = NSHostingController(rootView: AnyView(editor))
            self.isPresented = isPresented
            super.init()

            hostingController.sizingOptions = [.preferredContentSize]
            popover.contentViewController = hostingController
            popover.behavior = .applicationDefined
            popover.animates = true
            popover.delegate = self
        }

        func attach(to view: FlippedPopoverAnchorView) {
            anchorView = view
            view.windowDidChange = { [weak self, weak view] in
                guard let self, let view else { return }
                self.anchorWindowDidChange(for: view)
            }
            anchorWindowDidChange(for: view)
        }

        func update(editor: Editor, isPresented: Binding<Bool>, anchorView: FlippedPopoverAnchorView) {
            self.isPresented = isPresented
            self.anchorView = anchorView
            hostingController.rootView = AnyView(editor)

            guard !isTearingDown else { return }
            if isPresented.wrappedValue {
                presentIfPossible()
            } else if popover.isShown {
                log("close reason=binding")
                popover.close()
            }
        }

        func popoverDidClose(_ notification: Notification) {
            log("didClose")
            removeEventMonitors()
            removePositioningView()
            guard !isTearingDown, isPresented.wrappedValue else { return }
            isPresented.wrappedValue = false
        }

        func tearDown() {
            guard !isTearingDown else { return }
            isTearingDown = true
            removeEventMonitors()
            removeParentWindowCloseObserver()
            removePositioningView()
            if popover.isShown {
                log("close reason=dismantle")
                popover.close()
            }
            popover.delegate = nil
            anchorView = nil
            parentWindow = nil
        }

        private func anchorWindowDidChange(for view: FlippedPopoverAnchorView) {
            guard let window = view.window else {
                removeParentWindowCloseObserver()
                parentWindow = nil
                if popover.isShown {
                    dismiss(reason: "anchor detached")
                }
                return
            }

            if let parentWindow, parentWindow !== window, popover.isShown {
                dismiss(reason: "anchor window changed")
            }
            if parentWindow !== window {
                removeParentWindowCloseObserver()
                observeParentWindowClose(of: window)
            }
            parentWindow = window
            presentIfPossible()
        }

        private func observeParentWindowClose(of window: NSWindow) {
            parentWindowCloseObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.parentWindowWillClose()
                }
            }
        }

        private func removeParentWindowCloseObserver() {
            guard let parentWindowCloseObserver else { return }
            NotificationCenter.default.removeObserver(parentWindowCloseObserver)
            self.parentWindowCloseObserver = nil
        }

        private func removePositioningView() {
            positioningView?.removeFromSuperview()
            positioningView = nil
        }

        private func parentWindowWillClose() {
            removeParentWindowCloseObserver()
            if popover.isShown {
                dismiss(reason: "parent-window-close")
            } else if isPresented.wrappedValue {
                isPresented.wrappedValue = false
            }
        }

        private func presentIfPossible() {
            guard !isTearingDown,
                isPresented.wrappedValue,
                !popover.isShown,
                let anchorView,
                let window = anchorView.window,
                let contentView = window.contentView
            else { return }

            let contentCenterInWindow = contentView.convert(
                NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY),
                to: nil
            )
            let positioningFrameInWindow = ToolbarEditorPopoverRules.anchorFrame(
                centerX: contentCenterInWindow.x, layoutTop: window.contentLayoutRect.maxY)
            let positioningFrame = contentView.convert(positioningFrameInWindow, from: nil)
            let positioningView = FlippedPopoverPositioningView(frame: positioningFrame)
            contentView.addSubview(positioningView)
            self.positioningView = positioningView

            // NSPopover ignores positioning rects outside the view's visibleRect.
            // Keep the zero-size representable as a window probe and anchor in-content.
            guard positioningView.visibleRect.contains(positioningView.bounds) else {
                log("show skipped=anchor-not-visible frame=\(GlassDebug.rect(positioningView.visibleRect))")
                removePositioningView()
                return
            }

            installEventMonitors()
            log(
                "show window=\(window.windowNumber) content=\(GlassDebug.rect(contentView.bounds)) "
                    + "layout=\(GlassDebug.rect(window.contentLayoutRect)) "
                    + "anchor=\(GlassDebug.rect(positioningView.bounds))"
            )
            popover.show(relativeTo: positioningView.bounds, of: positioningView, preferredEdge: .maxY)
            if !popover.isShown {
                log("show failed=popover-not-shown")
                removeEventMonitors()
                removePositioningView()
            }
        }

        private func installEventMonitors() {
            guard eventMonitors.isEmpty else { return }

            let keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.handleKeyDown(event)
                }
                return event
            }
            if let keyMonitor { eventMonitors.append(keyMonitor) }

            let mouseEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
            let mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: mouseEvents) { [weak self] event in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.handleMouseDown(event)
                }
                return event
            }
            if let mouseMonitor { eventMonitors.append(mouseMonitor) }
        }

        private func removeEventMonitors() {
            for monitor in eventMonitors {
                NSEvent.removeMonitor(monitor)
            }
            eventMonitors.removeAll()
        }

        private func handleKeyDown(_ event: NSEvent) {
            guard popover.isShown,
                ToolbarEditorPopoverRules.closesOnKey(
                    event.keyCode,
                    inOurWindows: event.window === parentWindow || event.window === hostingController.view.window)
            else {
                return
            }
            dismiss(reason: "escape")
        }

        private func handleMouseDown(_ event: NSEvent) {
            guard popover.isShown else { return }
            let inParent = parentWindow != nil && event.window === parentWindow
            switch ToolbarEditorPopoverRules.click(
                inPopover: event.window === hostingController.view.window, inParent: inParent,
                y: event.locationInWindow.y, contentTop: parentWindow?.contentLayoutRect.maxY ?? 0)
            {
            case .inside: return
            case .toolbarBand:
                log("outside-click ignored=toolbar-band y=\(event.locationInWindow.y)")
            case .outside:
                dismiss(reason: "outside-click type=\(event.type.rawValue)")
            }
        }

        private func dismiss(reason: String) {
            guard popover.isShown else { return }
            log("close reason=\(reason)")
            if isPresented.wrappedValue {
                isPresented.wrappedValue = false
            }
            popover.close()
        }

        private func log(_ message: String) {
            GlassDebug.log("editor.popover", message)
        }
    }
}

@MainActor
private final class FlippedPopoverAnchorView: NSView {
    var windowDidChange: (() -> Void)?

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        windowDidChange?()
    }
}

@MainActor
private final class FlippedPopoverPositioningView: NSView {
    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}
