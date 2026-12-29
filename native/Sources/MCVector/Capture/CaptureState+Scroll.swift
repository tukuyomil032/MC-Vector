// SPDX-License-Identifier: GPL-3.0-or-later
#if DEBUG
    import AppKit

    /// What one scroll view measured in one frame.
    struct ScrollSample: Equatable {
        var visible: CGSize
        var content: CGSize
        var showsScroller: Bool

        /// Taller than what shows, so it scrolls and may show a scroll bar.
        var overflows: Bool { content.height > visible.height + 0.5 }
    }

    /// The frames of one scroll view, from its first to the settled one.
    struct ScrollTrace {
        var samples: [ScrollSample] = []

        /// Content that fits in the end was too tall for a moment: a scroll bar flashes.
        var flashed: Bool {
            guard let last = samples.last, !last.overflows else { return false }
            return samples.contains { $0.overflows || $0.showsScroller }
        }

        /// The width changed by more than the part of a point that a moving screen wavers by,
        /// so the content moved sideways. A scroll bar takes about 17 points.
        var movedSideways: Bool {
            let widths = samples.map(\.visible.width)
            return (widths.max() ?? 0) - (widths.min() ?? 0) > 1.5
        }
    }

    /// Reads every scroll view of the content, about once per frame. A timer drives it:
    /// a display link may stay silent where no display refreshes, as on a CI machine.
    @MainActor
    private final class ScrollRecorder: NSObject {
        private let window: NSWindow
        private var timer: Timer?
        private(set) var readings = 0
        private(set) var traces: [ObjectIdentifier: ScrollTrace] = [:]
        private var known: Set<ObjectIdentifier> = []
        /// Kept, so that an address is not used again for another view.
        private var views: [NSScrollView] = []

        init(window: NSWindow) {
            self.window = window
            super.init()
            // The last screen's views fade out for a moment; they are not the new screen's.
            views = scrollViews()
            known = Set(views.map(ObjectIdentifier.init))
        }

        func start() {
            let timer = Timer(
                timeInterval: 1 / 120, target: self, selector: #selector(frame), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func stop() -> [ScrollTrace] {
            timer?.invalidate()
            return views.compactMap { traces[ObjectIdentifier($0)] }
        }

        @objc private func frame() {
            readings += 1
            for view in scrollViews() {
                let id = ObjectIdentifier(view)
                guard !known.contains(id) else { continue }
                if traces[id] == nil { views.append(view) }
                // The parts under the toolbar and the sidebar do not count as visible.
                var visible = view.contentView.bounds.size
                visible.height -= view.contentInsets.top + view.contentInsets.bottom
                visible.width -= view.contentInsets.left + view.contentInsets.right
                let sample = ScrollSample(
                    visible: visible, content: view.documentView?.frame.size ?? .zero,
                    showsScroller: view.scrollerStyle == .legacy && view.hasVerticalScroller
                        && view.verticalScroller?.isHidden == false)
                if traces[id]?.samples.last != sample { traces[id, default: ScrollTrace()].samples.append(sample) }
            }
        }

        /// Where every scroll view of the window is, the sidebar's too, for a failure's message.
        var places: String {
            scrollViews(everywhere: true).map {
                let frame = $0.convert($0.bounds, to: nil)
                let name = String(describing: type(of: $0)).prefix(24)
                return "\(name) x\(Int(frame.minX)) w\(Int(frame.width)) h\(Int(frame.height))"
                    + " left\(Int($0.contentInsets.left))"
                    + (known.contains(ObjectIdentifier($0)) ? " old" : "")
            }.joined(separator: ", ")
        }

        /// The sidebar's list is left out by its middle: content may reach under the sidebar.
        private func scrollViews(everywhere: Bool = false) -> [NSScrollView] {
            var found: [NSScrollView] = []
            var queue = window.contentView.map { [$0] } ?? []
            while let view = queue.popLast() {
                if let scroll = view as? NSScrollView,
                    everywhere || scroll.convert(scroll.bounds, to: nil).midX > 250
                {
                    found.append(scroll)
                }
                queue.append(contentsOf: view.subviews)
            }
            return found
        }
    }

    extension CaptureState {
        /// VERIFY-scroll-steady: goes to every screen and checks that no scroll bar flashes and
        /// that the content does not move sideways while the screen comes in.
        static func verifySteadyScrolling(app: AppState) async {
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else {
                check("window", false, "no main window")
                return
            }
            // The first screen has to be gone, or going back to it finds the same view.
            app.navigate(to: .console)
            try? await Task.sleep(for: .milliseconds(1_500))
            // A tall window and a low one, in which the Dashboard only just fits.
            for height in [800, 680] {
                resizeMainWindow(to: CGSize(width: 1_200, height: height))
                for route in [AppRoute.dashboard, .proxy, .proxyHelp, .ngrokGuide] {
                    app.navigate(to: .console)
                    try? await Task.sleep(for: .milliseconds(700))
                    let recorder = ScrollRecorder(window: window)
                    recorder.start()
                    app.navigate(to: route)
                    try? await Task.sleep(for: .milliseconds(1_200))
                    let traces = recorder.stop()
                    for trace in traces {
                        let steps = trace.samples.map {
                            "\(Int($0.content.height))/\(Int($0.visible.height))×\(Int($0.visible.width))"
                                + ($0.showsScroller ? "|" : "")
                        }
                        signal("[capture] scroll \(route.rawValue) \(height): " + steps.joined(separator: " → "))
                    }
                    check(
                        "\(route.rawValue) \(height) steady",
                        !traces.isEmpty && traces.allSatisfy { !$0.flashed && !$0.movedSideways },
                        traces.isEmpty
                            ? "no new scroll view in \(recorder.readings) readings; now: \(recorder.places)"
                            : "a scroll bar flashed or the width changed")
                }
            }
        }
    }
#endif
