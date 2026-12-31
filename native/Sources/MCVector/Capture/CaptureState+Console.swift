// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import Darwin
    import MCVectorCore

    extension CaptureState {
        /// Prints the lines of a starting Paper server. The last one wraps and is the first that no
        /// longer fits, where following the end once laid the lines out forever and froze the app.
        /// Then: the end stays in view through a burst past the line limit, a search still scrolls,
        /// and a reader who scrolled up is left alone.
        static func verifyConsoleFollows(app: AppState, runtime: ServerRuntime) async {
            let server = "server-1"
            runtime.setForCapture(serverID: server, status: "online", lines: [], memory: nil)
            app.navigate(to: .console)
            try? await Task.sleep(for: .seconds(1))
            for line in paperLines {
                runtime.appendForCapture(serverID: server, text: line)
                try? await Task.sleep(for: .milliseconds(100))
            }
            await checkConsole("first overflow", atEnd: true)
            // Again at other paces, and with "jump to latest" pressed while lines still arrive.
            let rounds = Int(ProcessInfo.processInfo.environment["STRESS_ROUNDS"] ?? "") ?? 3
            for round in 0..<rounds {
                app.navigate(to: .dashboard)
                runtime.setForCapture(serverID: server, status: "online", lines: [], memory: nil)
                try? await Task.sleep(for: .milliseconds(300))
                app.navigate(to: .console)
                try? await Task.sleep(for: .milliseconds(300))
                let pace = Duration.milliseconds(20 + 40 * (round % 4))
                for (index, line) in paperLines.enumerated() {
                    runtime.appendForCapture(serverID: server, text: line)
                    if index > 20 { try? await Task.sleep(for: pace) }
                }
                scrollConsole(up: 5)
                try? await Task.sleep(for: pace)
                let trail = Task { await consoleTrail(for: .milliseconds(500) + pace * 4) }
                ConsoleView.captureAction = .jumpLatest
                for _ in 0..<4 {
                    runtime.appendForCapture(serverID: server, text: paperLines[27])
                    try? await Task.sleep(for: pace)
                }
                try? await Task.sleep(for: .milliseconds(500))
                signal("[e2e] console, round \(round), jump: \(await trail.value)")
                let below = distanceBelowConsole() ?? .infinity
                check("console, round \(round): follows", below < 8, "\(Int(below)) pt below")
            }

            // A stress run repeats only the jumps.
            if rounds > 3 { return }

            ConsoleView.captureAction = .openSearch("spark")
            await checkConsole("search", atEnd: nil)
            ConsoleView.captureAction = .closeSearch
            try? await Task.sleep(for: .milliseconds(500))
            ConsoleView.captureAction = .jumpLatest
            try? await Task.sleep(for: .seconds(1))

            for index in 0..<(ServerRuntime.maxLines + 200) {
                runtime.appendForCapture(serverID: server, text: paperLines[index % paperLines.count])
                if index % 200 == 0 { try? await Task.sleep(for: .milliseconds(40)) }
            }
            await checkConsole("burst past the limit", atEnd: true)
            // At the limit each new line also drops the oldest, so the height hardly changes.
            for _ in 0..<10 {
                runtime.appendForCapture(serverID: server, text: consoleLine(60))
                try? await Task.sleep(for: .milliseconds(60))
            }
            await checkConsole("lines at the limit", atEnd: true)

            runtime.setForCapture(serverID: server, status: "online", lines: [], memory: nil)
            for _ in 0..<120 { runtime.appendForCapture(serverID: server, text: consoleLine(60)) }
            try? await Task.sleep(for: .seconds(1))
            // Where the log was at each step, to tell a scroll that did nothing from one undone later.
            var trail = [consolePlace()]
            // The rows out of view have a guessed height. On macOS 26 the first scroll replaces the
            // guess, and a log that gets shorter ends up at its end again: a reader scrolls on.
            for _ in 0..<3 where (distanceBelowConsole() ?? 0) < 8 {
                scrollConsole(up: 60)
                trail.append(consolePlace())
                try? await Task.sleep(for: .milliseconds(300))
                trail.append(consolePlace())
            }
            for _ in 0..<5 {
                runtime.appendForCapture(serverID: server, text: consoleLine(60))
                try? await Task.sleep(for: .milliseconds(60))
                trail.append(consolePlace())
            }
            signal("[e2e] console, a little scrolled up: \(trail.joined(separator: " > "))")
            await checkConsole("a little scrolled up", atEnd: false)
            ConsoleView.captureAction = .jumpLatest
            await checkConsole("jump to latest", atEnd: true)
            ConsoleView.captureAction = .scrollToTop
            try? await Task.sleep(for: .seconds(1))
            for _ in 0..<10 { runtime.appendForCapture(serverID: server, text: consoleLine(60)) }
            await checkConsole("scrolled up", atEnd: false)
        }

        /// The main thread rests, and the log is at its end or not.
        private static func checkConsole(_ name: String, atEnd: Bool?) async {
            try? await Task.sleep(for: .milliseconds(1200))
            let before = threadSeconds()
            try? await Task.sleep(for: .seconds(1))
            let used = threadSeconds() - before
            check("console, \(name): rests", used < 0.5, String(format: "%.2f s of work in 1 s", used))
            guard let atEnd else { return }
            guard let below = distanceBelowConsole() else { return check("console, \(name): log", false) }
            check("console, \(name): at the end is \(atEnd)", (below < 8) == atEnd, "\(Int(below)) pt below")
        }

        private static func scrollConsole(up points: CGFloat) {
            guard let log = consoleScrollView() else { return }
            log.contentView.scroll(to: NSPoint(x: 0, y: log.contentView.bounds.minY - points))
            log.reflectScrolledClipView(log.contentView)
        }

        /// How much of the log lies below what the window shows.
        private static func distanceBelowConsole() -> CGFloat? {
            guard let log = consoleScrollView(), let document = log.documentView else { return nil }
            return document.frame.height - log.contentView.bounds.maxY
        }

        /// Every place the log was in, with the time in ms and "+" while it follows new lines.
        private static func consoleTrail(for duration: Duration) async -> String {
            let start = ContinuousClock.now
            var places: [String] = []
            var last = ""
            while ContinuousClock.now - start < duration {
                let place = consolePlace() + (ConsoleView.captureFollows ? "+" : "")
                if place != last { places.append("\(Int((ContinuousClock.now - start) / .milliseconds(1))):\(place)") }
                last = place
                try? await Task.sleep(for: .milliseconds(8))
            }
            return places.joined(separator: " ")
        }

        /// The log's height and how much of it is below the visible part.
        private static func consolePlace() -> String {
            guard let log = consoleScrollView(), let document = log.documentView else { return "no log" }
            return "\(Int(document.frame.height))/\(Int(document.frame.height - log.contentView.bounds.maxY))"
        }

        private static func consoleScrollView() -> NSScrollView? {
            func scrollViews(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
            }
            let main = NSApp.windows.first { $0.isVisible && $0.canBecomeMain }
            let logs = main?.contentView.map(scrollViews) ?? []
            return logs.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        }

        /// A Paper 1.21.10 start up to the first line that does not fit. Real text: whether the
        /// layout goes wrong depends on where the lines wrap.
        private static let paperLines: [String] = [
            "Downloading mojang_1.21.10.jar",
            "Applying patches",
            "Starting org.bukkit.craftbukkit.Main",
            "*** Warning, you've not updated in a while! ***",
            "*** Please download a new build from https://papermc.io/downloads/paper ***",
            "2026-12-31T07:58:59.290265Z ServerMain WARN Advanced terminal features are not available i"
                + "n this environment",
            "[16:58:59 INFO]: [bootstrap] Running Java 27 (OpenJDK 64-Bit Server VM 27.0.1.0.3; Homebre"
                + "w Homebrew) on Mac OS X 27.2.1 (aarch64)",
            "[16:58:59 INFO]: [bootstrap] Loading Paper 1.21.10-130-ver/1.21.10@8043efd (2026-01-04T21:"
                + "00:59Z) for Minecraft 1.21.10",
            "[16:58:59 INFO]: [PluginInitializerManager] Initializing plugins...",
            "WARNING: A terminally deprecated method in sun.misc.Unsafe has been called",
            "WARNING: sun.misc.Unsafe::allocateMemory has been called by io.netty.util.internal.Platfor"
                + "mDependent0$2 (file:/Volumes/Servers/survival/survival/survival/survival/survival/survival"
                + "/survival/survival/survival/survival/survival/survival/survival/survival/survival/survival"
                + "/survival/sur/netty-common-4.1.118.Final.jar)",
            "WARNING: Please consider reporting this to the maintainers of class io.netty.util.internal"
                + ".PlatformDependent0$2",
            "WARNING: sun.misc.Unsafe::allocateMemory will be removed in a future release",
            "[16:59:00 INFO]: [PluginInitializerManager] Initialized 0 plugins",
            "[16:59:00 INFO]: [ReobfServer] Remapping server...",
            "[16:59:04 INFO]: Environment: Environment[sessionHost=https://sessionserver.mojang.com, se"
                + "rvicesHost=https://api.minecraftservices.com, profilesHost=https://api.mojang.com, name=PR"
                + "OD]",
            "[16:59:04 INFO]: Found new data pack file/bukkit, loading it automatically",
            "[16:59:04 INFO]: Found new data pack paper, loading it automatically",
            "[16:59:05 INFO]: No existing world data, creating new world",
            "[16:59:06 INFO]: [ReobfServer] Done remapping server in 5324ms.",
            "[16:59:06 INFO]: Loaded 1461 recipes",
            "[16:59:06 INFO]: Loaded 1574 advancements",
            "[16:59:06 INFO]: [ca.spottedleaf.dataconverter.minecraft.datatypes.MCTypeRegistry] Initial"
                + "ising converters for DataConverter...",
            "[16:59:06 INFO]: [ca.spottedleaf.dataconverter.minecraft.datatypes.MCTypeRegistry] Finishe"
                + "d initialising converters for DataConverter in 269.6ms",
            "[16:59:06 INFO]: Starting minecraft server version 1.21.10",
            "[16:59:06 INFO]: Loading properties",
            "[16:59:06 INFO]: This server is running Paper version 1.21.10-130-ver/1.21.10@8043efd (202"
                + "6-01-04T21:00:59Z) (Implementing API version 1.21.10-R0.1-SNAPSHOT)",
            "[16:59:06 INFO]: [spark] This server bundles the spark profiler. For more information plea"
                + "se visit https://docs.papermc.io/paper/profiling",
        ]

        private static func consoleLine(_ length: Int) -> String {
            let words = "[16:59:06 INFO]: Preparing the start region for a dimension with a long name "
            return String(String(repeating: words, count: length / words.count + 1).prefix(length))
        }

        /// The processor time this (the main) thread has used so far.
        private static func threadSeconds() -> Double {
            Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1_000_000_000
        }
    }
#endif
