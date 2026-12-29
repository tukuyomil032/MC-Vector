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
