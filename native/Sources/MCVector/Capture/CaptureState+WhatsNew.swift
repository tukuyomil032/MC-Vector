// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import CryptoKit

    extension CaptureState {
        /// The window with the new features, while it is open.
        @MainActor
        static var whatsNewWindow: NSWindow? {
            NSApp.windows.first { $0.isVisible && $0.identifier == WhatsNewWindow.identifier }
        }

        /// What the main window does at launch; set by it.
        static var greet: (OnboardingCoordinator, WhatsNewCoordinator) -> Void = { _, _ in }

        /// VERIFY-whats-new: an update to 0.0.2, launch by launch: without a network, together with
        /// the welcome tour, on its own, and afterwards. The recordings come from a server on this
        /// Mac; the person's own settings and caches are not touched.
        @MainActor
        static func verifyWhatsNew() async {
            buildAccessibilityTree()
            let suite = "com.tukuyomi032.mcvector.verify-whats-new"
            guard let defaults = UserDefaults(suiteName: suite) else { return check("defaults", false, "none") }
            let root = URL.temporaryDirectory.appending(path: "verify-whats-new-\(UUID().uuidString)")
            defaults.removePersistentDomain(forName: suite)
            defer {
                defaults.removePersistentDomain(forName: suite)
                try? FileManager.default.removeItem(at: root)
            }
            // Someone who had 0.0.1.
            defaults.set(true, forKey: WhatsNewRules.sparkleLaunchedKey)

            var files: [String: Data] = [:]
            for page in [TourPage.files, .plugins, .backups] {
                guard let film = page.video(language: L10n.language), let data = try? Data(contentsOf: film) else {
                    return check("sample films", false, page.rawValue)
                }
                files["/\(page.rawValue).mp4"] = data
            }
            let server = CaptureFileServer(files: files)
            guard let port = await server.start() else { return check("server", false, "no port") }
            defer { server.stop() }
            guard let release = sampleRelease(files: files, port: port) else { return check("release", false, "none") }
            let launch = { (version: String) in
                let onboarding = OnboardingCoordinator(defaults: defaults, isAutomated: false)
                let whatsNew = WhatsNewCoordinator(
                    version: version, releases: [release], media: WhatsNewMedia(root: root), defaults: defaults,
                    isAutomated: false)
                greet(onboarding, whatsNew)
                return (onboarding, whatsNew)
            }
            let folder = root.appending(path: "0.0.2")
            let films = { (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.count ?? 0 }
            let isSeen = { defaults.string(forKey: WhatsNewRules.seenVersionKey) != nil }
            let isEmpty = { !FileManager.default.fileExists(atPath: root.path) }

            // With the tour: only that one opens, but the recordings are fetched.
            let (tour, first) = launch("0.0.2")
            if OnboardingRules.supportsTour {
                check("the tour opens first", tour.showsTour, "no tour")
                check("the films arrive meanwhile", await waitForCaptureCondition { first.isSettled }, "loading")
                check("all films are kept", films() == files.count, "\(films())")
                check("nothing over the tour", whatsNewWindow == nil && !isSeen(), "open")
                tour.endTour()
            } else {
                await closeWhatsNew()
                defaults.removeObject(forKey: WhatsNewRules.seenVersionKey)
                defaults.set(OnboardingRules.tourVersion, forKey: OnboardingRules.tourVersionKey)
            }

            // Offline, with nothing kept: silence, and nothing is remembered.
            server.stop()
            try? FileManager.default.removeItem(at: root)
            let (_, offline) = launch("0.0.2")
            check("gives up offline", await waitForCaptureCondition(attempts: 60) { offline.isSettled }, "loading")
            try? await Task.sleep(for: .milliseconds(500))
            check("nothing opens offline", whatsNewWindow == nil && !isSeen(), "open, or remembered")

            check("server again", await server.start(port: port) != nil, "port taken")
            let (_, beta) = launch("0.0.2-beta.6")
            check("nothing for a beta", await waitForCaptureCondition { beta.isSettled }, "loading")
            check("no download for a beta", films() == 0 && !isSeen(), "\(films())")

            let (_, shown) = launch("0.0.2")
            guard await waitForCaptureCondition(attempts: 60, { whatsNewWindow != nil }), let window = whatsNewWindow
            else { return check("opens", false, "films=\(films()) error=\(String(describing: shown.failure))") }
            check("opens over the main window", window.parent != nil, "alone")
            let room = window.screen?.visibleFrame ?? .zero
            check("is all on the screen", room.contains(window.frame), "\(window.frame) in \(room)")
            await walkWhatsNew(release, in: window)
            check("is remembered", isSeen(), "not")
            check("the films are deleted", await waitForCaptureCondition { isEmpty() }, "\(films())")

            let served = server.count
            let (_, later) = launch("0.0.2")
            check("settles at once", await waitForCaptureCondition { later.isSettled }, "loading")
            try? await Task.sleep(for: .milliseconds(500))
            check("only once", whatsNewWindow == nil && server.count == served, "opens or downloads again")

            await verifyOtherWaysOut(defaults: defaults, isEmpty: isEmpty, launch: { launch("0.0.2").1 })
        }

        /// On to the last feature, back once, and out with its button.
        @MainActor
        private static func walkWhatsNew(_ release: WhatsNewRelease, in window: NSWindow) async {
            let shows = { (index: Int) in
                !texts(release.features[index].words(language: L10n.language).text, in: window).isEmpty
            }
            let next = L10n.t("whatsNew.continue")
            check("starts with the first feature", await waitForCaptureCondition { shows(0) }, "another")
            check("no way back from it", buttons(L10n.t("whatsNew.back"), in: window).isEmpty, "a button")
            await click(next, in: window, opens: { shows(1) })
            await click(L10n.t("whatsNew.back"), in: window, opens: { shows(0) })
            await click(next, in: window, opens: { shows(1) })
            await click(next, in: window, opens: { shows(2) })
            await click(L10n.t("whatsNew.finish"), in: window, opens: { whatsNewWindow == nil })
        }

        /// ✓ and Esc on the first feature count as seen, too.
        @MainActor
        private static func verifyOtherWaysOut(
            defaults: UserDefaults, isEmpty: @escaping () -> Bool, launch: () -> WhatsNewCoordinator
        ) async {
            for way in ["button", "escape"] {
                defaults.removeObject(forKey: WhatsNewRules.seenVersionKey)
                // The app keeps it for as long as it runs; the window goes with it.
                let whatsNew = launch()
                defer { withExtendedLifetime(whatsNew) {} }
                guard await waitForCaptureCondition(attempts: 60, { whatsNewWindow != nil }),
                    let window = whatsNewWindow
                else { return check("\(way): opens", false, "no window") }
                if way == "button" {
                    await click(L10n.t("whatsNew.close"), in: window, opens: { whatsNewWindow == nil })
                } else {
                    try? await Task.sleep(for: .milliseconds(600))
                    _ = pressKey("\u{1B}", code: 53, in: window)
                    check("escape: closes", await waitForCaptureCondition { whatsNewWindow == nil }, "still there")
                }
                let isSeen = await waitForCaptureCondition {
                    defaults.string(forKey: WhatsNewRules.seenVersionKey) == "0.0.2"
                }
                check("\(way): is remembered", isSeen, "not")
                check("\(way): the films are deleted", await waitForCaptureCondition(isEmpty), "still there")
            }
        }

        @MainActor
        private static func closeWhatsNew() async {
            _ = await waitForCaptureCondition(attempts: 60) { whatsNewWindow != nil }
            guard let window = whatsNewWindow else { return }
            _ = pressKey("\u{1B}", code: 53, in: window)
            _ = await waitForCaptureCondition { whatsNewWindow == nil }
        }

        private static func sampleRelease(files: [String: Data], port: UInt16) -> WhatsNewRelease? {
            guard let version = AppVersion("0.0.2") else { return nil }
            let features = files.sorted { $0.key < $1.key }.compactMap { path, data -> WhatsNewRelease.Feature? in
                guard let url = URL(string: "http://127.0.0.1:\(port)\(path)") else { return nil }
                let clip = WhatsNewRelease.Clip(
                    url: url, size: data.count,
                    sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined())
                return WhatsNewRelease.Feature(
                    id: path, en: .init(title: "Title \(path)", text: "Text \(path)", video: clip),
                    ja: .init(title: "見出し \(path)", text: "説明 \(path)", video: clip))
            }
            return WhatsNewRelease(version: version, features: features)
        }

        /// PLAYGROUND-whatsNew-open-keys: Return goes on, ← goes back and Esc closes.
        @MainActor
        static func walkWhatsNewByKeys() async {
            try? await Task.sleep(for: .seconds(2))
            for (name, characters, code) in [
                ("return", "\r", 36), ("return", "\r", 36), ("left", "\u{F702}", 123), ("return", "\r", 36),
                ("return", "\r", 36), ("escape", "\u{1B}", 53),
            ] as [(String, String, UInt16)] {
                guard let window = whatsNewWindow else {
                    signal("[capture] what's new: closed before \(name)")
                    return
                }
                let isTaken = pressKey(characters, code: code, in: window)
                signal("[capture] what's new: \(name) taken=\(isTaken)")
                try? await Task.sleep(for: .milliseconds(1500))
            }
            signal("[capture] what's new: closed=\(whatsNewWindow == nil)")
        }

        /// PLAYGROUND-whatsNew-open-clicks: goes through the features with the mouse, back once, and
        /// closes with the last button. Also says where the window can be dragged.
        @MainActor
        static func walkWhatsNewByClicks() async {
            buildAccessibilityTree()
            try? await Task.sleep(for: .seconds(3))
            guard let window = whatsNewWindow, let content = window.contentView else {
                signal("[capture] what's new: did not open")
                return
            }
            signal("[capture] what's new: size=\(window.frame.size)")
            for share in [0.75, 0.25] {
                let point = NSPoint(x: content.bounds.width * 0.3, y: content.bounds.height * share)
                let view = content.hitTest(point)
                signal("[capture] what's new: drags at \(share)=\(view?.mouseDownCanMoveWindow ?? true)")
            }
            for key in ["continue", "continue", "back", "continue", "continue", "finish"] {
                let title = L10n.t("whatsNew.\(key)")
                guard let frame = buttons(title, in: window).first else {
                    signal("[capture] what's new: no button \(key)")
                    return
                }
                await press(at: frame, in: window)
                signal("[capture] what's new: pressed \(key)")
                try? await Task.sleep(for: .milliseconds(1300))
            }
            signal("[capture] what's new: closed=\(whatsNewWindow == nil)")
        }

        @MainActor
        private static func pressKey(_ characters: String, code: UInt16, in window: NSWindow) -> Bool {
            let flags: NSEvent.ModifierFlags = code == 123 ? [.numericPad, .function] : []
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags,
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                    characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { return false }
            return window.performKeyEquivalent(with: event)
        }
    }
#endif
