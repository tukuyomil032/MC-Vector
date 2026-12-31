// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// What a drop target asks about a drag. AppKit's own drags follow the Mac's real pointer; this
    /// one follows the drawn pointer of a recording, and the app's drop code answers it as usual.
    @MainActor
    final class FilmDrag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        let draggingDestinationWindow: NSWindow?
        let draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]
        let draggingSource: Any? = nil
        let draggingSequenceNumber = 1
        var draggingLocation: NSPoint = .zero
        var draggedImageLocation: NSPoint { draggingLocation }
        let draggedImage: NSImage? = nil
        var draggingFormation: NSDraggingFormation = .default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        let springLoadingHighlight: NSSpringLoadingHighlight = .none
        /// The view the drag is over.
        private var target: NSView?

        init(_ id: String, over window: NSWindow) {
            draggingDestinationWindow = window
            super.init()
            draggingPasteboard.clearContents()
            draggingPasteboard.setString(id, forType: .string)
        }

        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(
            options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
            searchOptions: [NSPasteboard.ReadingOptionKey: Any],
            using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void
        ) {}

        /// Tells whatever is under a place on screen that the drag is there.
        func move(to place: CGPoint) {
            guard let window = draggingDestinationWindow else { return }
            draggingLocation = window.convertPoint(fromScreen: place)
            let next = window.frame.contains(place) ? Self.target(at: draggingLocation, in: window) : nil
            if next !== target {
                target?.draggingExited(self)
                target = next
                _ = next?.draggingEntered(self)
            } else {
                _ = next?.draggingUpdated(self)
            }
        }

        /// Lets go. Returns whether something took it.
        func drop() -> Bool {
            defer { draggingPasteboard.releaseGlobally() }
            guard let target, target.prepareForDragOperation(self), target.performDragOperation(self) else {
                return false
            }
            target.concludeDragOperation(self)
            return true
        }

        /// The topmost view there that takes drops.
        private static func target(at point: NSPoint, in window: NSWindow) -> NSView? {
            func search(_ view: NSView) -> NSView? {
                guard !view.isHidden, view.convert(view.bounds, to: nil).contains(point) else { return nil }
                for child in view.subviews.reversed() {
                    if let found = search(child) { return found }
                }
                return view.registeredDraggedTypes.isEmpty ? nil : view
            }
            return (window.contentView?.superview ?? window.contentView).flatMap(search)
        }
    }

    extension FilmPointer {
        /// Carries a button of a toolbar that is being customized to another place.
        func carry(
            _ id: String, picture: some View, over window: NSWindow, to end: CGPoint, seconds: Double
        ) async -> Bool {
            hold(true)
            defer { hold(false) }
            try? await Task.sleep(for: .milliseconds(120))
            _ = GlassBarDrag.shared.begin(id)
            let drag = FilmDrag(id, over: window)
            show(picture: picture)
            await move(to: end, seconds: seconds) { drag.move(to: $0) }
            // The buttons part for it.
            for _ in 0..<25 {
                drag.move(to: end)
                try? await Task.sleep(for: .milliseconds(20))
            }
            hidePicture()
            return drag.drop()
        }
    }
#endif
