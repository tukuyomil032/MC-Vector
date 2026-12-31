// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import QuartzCore
    import SwiftUI

    /// Where a pointer is on its way from one place to another: a slight arc, quick in the
    /// middle, with a long soft stop, as a calm hand moves a mouse.
    struct FilmPointerPath: Equatable {
        let from: CGPoint
        let to: CGPoint

        func point(at share: Double) -> CGPoint {
            let time = min(max(share, 0), 1)
            // Reaches full speed early and slows down for most of the way.
            let moved = 1 - pow(1 - time * time * (3 - 2 * time), 1.7)
            let bend = 0.07 * sin(.pi * moved)
            let (dx, dy) = (to.x - from.x, to.y - from.y)
            return CGPoint(x: from.x + dx * moved - dy * bend, y: from.y + dy * moved + dx * bend)
        }
    }

    /// A drawn pointer for the tour's recordings. It sends the app real mouse events, so that
    /// buttons and cards react; the Mac's own pointer stays where it is.
    @MainActor
    final class FilmPointer {
        private let panel: NSPanel
        private let layer = CALayer()
        private let main: NSWindow
        /// The tracking areas that know the pointer is in them.
        private var entered: Set<ObjectIdentifier> = []
        /// In screen coordinates, from the bottom left.
        private(set) var position: CGPoint
        /// A popover that takes the events while it is open.
        var popover: NSWindow?
        /// Whether the app is told that the mouse button is down.
        private var isHolding = false
        /// What is being dragged.
        private var picture: NSView?

        init(over main: NSWindow, at start: CGPoint) {
            self.main = main
            position = start
            panel = NSPanel(
                contentRect: main.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .floating
            panel.collectionBehavior = NSWindow.staysForFilm
            let view = NSView(frame: CGRect(origin: .zero, size: main.frame.size))
            view.wantsLayer = true
            panel.contentView = view

            let image = NSCursor.arrow.image
            let size = CGSize(width: image.size.width * 1.35, height: image.size.height * 1.35)
            layer.contents = image.layerContents(forContentsScale: 4)
            layer.contentsGravity = .resizeAspect
            layer.bounds.size = size
            // The tip of the arrow is the point that clicks.
            let tip = NSCursor.arrow.hotSpot
            layer.anchorPoint = CGPoint(x: tip.x / image.size.width, y: 1 - tip.y / image.size.height)
            layer.opacity = 0
            // Above a picture that is being dragged.
            layer.zPosition = 1
            view.layer?.addSublayer(layer)
            place(start)
            panel.orderFront(nil)
            standInForMouse()
        }

        /// SwiftUI asks where the mouse is when it hears that it moved: it gets this pointer's place.
        private func standInForMouse() {
            let inWindow: @convention(block) (NSWindow) -> NSPoint = { [weak self] window in
                MainActor.assumeIsolated { window.convertPoint(fromScreen: self?.position ?? .zero) }
            }
            let onScreen: @convention(block) (AnyObject) -> NSPoint = { [weak self] _ in
                MainActor.assumeIsolated { self?.position ?? .zero }
            }
            if let method = class_getInstanceMethod(
                NSWindow.self, #selector(getter: NSWindow.mouseLocationOutsideOfEventStream))
            {
                method_setImplementation(method, imp_implementationWithBlock(inWindow))
            }
            if let method = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.mouseLocation)) {
                method_setImplementation(method, imp_implementationWithBlock(onScreen))
            }
            let buttons: @convention(block) (AnyObject) -> Int = { [weak self] _ in
                MainActor.assumeIsolated { self?.isHolding == true ? 1 : 0 }
            }
            if let method = class_getClassMethod(NSEvent.self, #selector(getter: NSEvent.pressedMouseButtons)) {
                method_setImplementation(method, imp_implementationWithBlock(buttons))
            }
        }

        func close() { panel.orderOut(nil) }

        func fade(in shows: Bool) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(0.3)
            layer.opacity = shows ? 1 : 0
            CATransaction.commit()
        }

        /// Moves to a place on screen, one step per frame of the display.
        func move(to target: CGPoint, seconds: Double, onStep: ((CGPoint) -> Void)? = nil) async {
            let path = FilmPointerPath(from: position, to: target)
            let start = CACurrentMediaTime()
            let frames = FrameTicks(screen: main.screen)
            defer { frames.stop() }
            for await _ in frames.ticks {
                let share = (CACurrentMediaTime() - start) / seconds
                place(path.point(at: share))
                if let onStep { onStep(position) } else { send(.mouseMoved, to: window) }
                if share >= 1 { break }
            }
        }

        /// `count` 2 is a double click. AppKit's tables and text views take over from the press and
        /// wait for the release themselves: `isTracked` puts it in the queue before they do.
        func click(count: Int = 1, isTracked: Bool = false) async {
            // The window is asked for once: a sheet may open or close between the two events.
            let window = window
            for number in 1...count {
                press(true)
                if isTracked {
                    if let up = event(.leftMouseUp, in: window, clicks: number) { NSApp.postEvent(up, atStart: false) }
                    send(.leftMouseDown, to: window, clicks: number)
                    try? await Task.sleep(for: .milliseconds(90))
                } else {
                    send(.leftMouseDown, to: window, clicks: number)
                    try? await Task.sleep(for: .milliseconds(count == 1 ? 110 : 70))
                    send(.leftMouseUp, to: window, clicks: number)
                }
                press(false)
                if number < count { try? await Task.sleep(for: .milliseconds(80)) }
            }
        }

        /// Presses the mouse button for a drag, or lets it go.
        func hold(_ isDown: Bool) {
            isHolding = isDown
            press(isDown)
        }

        /// Shows what is being dragged under the pointer.
        func show(picture: some View) {
            let host = NSHostingView(rootView: picture)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            panel.contentView?.addSubview(host)
            self.picture = host
            place(position)
        }

        func hidePicture() {
            picture?.removeFromSuperview()
            picture = nil
        }

        /// The window that takes the events: the popover or the sheet while there is one.
        private var window: NSWindow {
            if let popover, popover.isVisible { return popover }
            return main.attachedSheet ?? main
        }

        private func place(_ point: CGPoint) {
            position = point
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            let spot = CGPoint(x: point.x - panel.frame.minX, y: point.y - panel.frame.minY)
            layer.position = spot
            if let picture {
                picture.setFrameOrigin(
                    CGPoint(x: spot.x - picture.frame.width / 2, y: spot.y - picture.frame.height / 2))
            }
            CATransaction.commit()
        }

        private func press(_ isDown: Bool) {
            CATransaction.begin()
            CATransaction.setAnimationDuration(isDown ? 0.09 : 0.2)
            layer.transform = isDown ? CATransform3DMakeScale(0.84, 0.84, 1) : CATransform3DIdentity
            CATransaction.commit()
        }

        private func event(_ type: NSEvent.EventType, in window: NSWindow, clicks: Int) -> NSEvent? {
            NSEvent.mouseEvent(
                with: type, location: window.convertPoint(fromScreen: position), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: type == .mouseMoved ? 0 : clicks, pressure: type == .leftMouseDown ? 1 : 0)
        }

        private func send(_ type: NSEvent.EventType, to window: NSWindow, clicks: Int = 1) {
            guard let event = event(type, in: window, clicks: clicks) else { return }
            if type == .mouseMoved {
                if let frame = window.contentView?.superview ?? window.contentView { hover(event, in: frame) }
            } else {
                window.sendEvent(event)
            }
        }

        /// macOS tells tracking areas about the real pointer only, so they are told about this one here.
        private func hover(_ event: NSEvent, in view: NSView) {
            for area in view.trackingAreas where area.options.contains(.mouseMoved) {
                guard let owner = area.owner as? NSResponder else { continue }
                if entered.insert(ObjectIdentifier(area)).inserted,
                    let entry = NSEvent.enterExitEvent(
                        with: .mouseEntered, location: event.locationInWindow, modifierFlags: [],
                        timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil, eventNumber: 0,
                        trackingNumber: Int(bitPattern: Unmanaged.passUnretained(area).toOpaque()), userData: nil)
                {
                    owner.mouseEntered(with: entry)
                }
                owner.mouseMoved(with: event)
            }
            for child in view.subviews where !child.isHidden { hover(event, in: child) }
        }
    }

    /// One tick for each frame of a screen.
    @MainActor
    private final class FrameTicks: NSObject {
        let ticks: AsyncStream<Void>
        private let continuation: AsyncStream<Void>.Continuation
        private var link: CADisplayLink?

        init(screen: NSScreen?) {
            (ticks, continuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
            super.init()
            link = (screen ?? NSScreen.main)?.displayLink(target: self, selector: #selector(tick))
            link?.add(to: .main, forMode: .common)
        }

        @objc private func tick() { continuation.yield() }

        func stop() {
            link?.invalidate()
            continuation.finish()
        }
    }
#endif
