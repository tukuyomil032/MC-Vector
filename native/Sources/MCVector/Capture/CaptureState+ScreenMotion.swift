// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import AppKit

    /// Counts the frames the main thread missed while something moves.
    @MainActor
    private final class FrameCounter: NSObject {
        private var link: CADisplayLink?
        private var last: CFTimeInterval?
        private(set) var frames = 0
        private(set) var missed = 0
        private(set) var longest: CFTimeInterval = 0

        func start(in view: NSView) {
            link = view.displayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
        }

        func stop() { link?.invalidate() }

        @objc private func frame(_ link: CADisplayLink) {
            defer { last = link.timestamp }
            guard let last else { return }
            let elapsed = link.timestamp - last
            frames += 1
            missed += max(0, Int((elapsed / link.duration).rounded()) - 1)
            longest = max(longest, elapsed)
        }
    }

    extension CaptureState {
        /// MOTION-sidebar-<route>: closes and opens the sidebar twice, for a recording of the blur.
        static func showSidebarMotion(_ id: String, app: AppState) async {
            let route = AppRoute(rawValue: String(id.dropFirst("MOTION-sidebar-".count))) ?? .dashboard
            app.navigate(to: route)
            Task {
                try? await Task.sleep(for: .seconds(3))
                // Asked directly: an action sent to nil needs the app to be in front.
                guard let split = splitViewController() else {
                    signal("[capture] no split view to toggle")
                    return
                }
                for turn in 0..<4 {
                    // As the menu does it, then as a click on the toolbar's button does.
                    if turn < 2 { split.toggleSidebar(nil) } else { await clickSidebarButton() }
                    try? await Task.sleep(for: .seconds(1.5))
                    let isClosed = split.splitViewItems.contains { $0.behavior == .sidebar && $0.isCollapsed }
                    signal("[capture] sidebar \(isClosed ? "closed" : "open")")
                }
            }
        }

        private static func clickSidebarButton() async {
            let item = NSApp.windows.compactMap(\.toolbar).flatMap(\.items).first {
                $0.itemIdentifier.rawValue.hasSuffix("toggleSidebar")
            }
            guard let view = item?.view, let window = view.window else {
                signal("[capture] no sidebar button")
                return
            }
            let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                {
                    window.sendEvent(event)
                }
                try? await Task.sleep(for: .milliseconds(90))
            }
        }

        private static func splitViewController() -> NSSplitViewController? {
            var queue = NSApp.windows.filter(\.canBecomeMain).compactMap(\.contentView)
            while let view = queue.popLast() {
                // The inspector has a split view of its own.
                if let split = view as? NSSplitView, let controller = split.delegate as? NSSplitViewController,
                    controller.splitViewItems.contains(where: { $0.behavior == .sidebar })
                {
                    return controller
                }
                queue.append(contentsOf: view.subviews)
            }
            return nil
        }

        /// PROXY-guide-<1…5>: a scene of the proxy guide on its still picture. "-light" and
        /// "-small" after the number show it in light mode and in a small window.
        /// PROXY-guide-play: the scenes one after another, for a film (CAPTURE_RECORD).
        static func showProxyGuide(_ id: String, app: AppState) {
            let options = id.dropFirst("PROXY-guide-".count).split(separator: "-")
            if options.contains("light") { NSApp.appearance = NSAppearance(named: .aqua) }
            if options.contains("small") { resizeMainWindow(to: CGSize(width: 820, height: 640)) }
            if let number = options.first.flatMap({ Int($0) }) {
                ProxyHelpView.captureScene = ProxyGuideScene(rawValue: number - 1)
            } else {
                ProxyHelpView.captureTour = true
            }
            app.navigate(to: .proxyHelp)
        }

        /// MOTION-plugins-scroll: scrolls through 60 or more live search results and prints the
        /// frames the main thread missed (needs the network).
        static func measurePluginScrolling(app: AppState) async {
            guard let server = app.selectedServer, let window = NSApp.windows.first(where: { $0.canBecomeMain })
            else { return }
            let model = app.plugins(for: server)
            app.navigate(to: .plugins)
            _ = await waitForCaptureCondition(attempts: 100) { !model.results.isEmpty }
            for _ in 0..<5 where model.results.count < 60 { await model.loadMore() }
            try? await Task.sleep(for: .seconds(3))
            var queue = window.contentView.map { [$0] } ?? []
            var tallest: NSScrollView?
            while let view = queue.popLast() {
                if let scroll = view as? NSScrollView,
                    (scroll.documentView?.frame.height ?? 0) > (tallest?.documentView?.frame.height ?? 0)
                {
                    tallest = scroll
                }
                queue.append(contentsOf: view.subviews)
            }
            guard let tallest, let document = tallest.documentView else { return }
            let counter = FrameCounter()
            counter.start(in: tallest)
            let end = document.frame.height - tallest.contentView.bounds.height
            let start = Date.now
            while case let time = Date.now.timeIntervalSince(start), time < 6 {
                // Down and back up again, about as fast as a flick.
                let progress = time < 3 ? time / 3 : 2 - time / 3
                tallest.contentView.scroll(to: NSPoint(x: 0, y: end * progress))
                tallest.reflectScrolledClipView(tallest.contentView)
                try? await Task.sleep(for: .milliseconds(4))
            }
            counter.stop()
            signal(
                "[capture] scrolled \(model.results.count) cards: \(counter.frames) frames, "
                    + "\(counter.missed) missed, longest \(Int(counter.longest * 1_000)) ms")
        }
    }
#endif
