// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassIntroKit
    import SwiftUI

    extension CaptureState {
        private static let spotlight = SpotlightWindow()
        private static let stage = DesktopStage()

        /// ONBOARDING-spotlight[-small]: the toolbar's Start button lit in a dark window. Checks
        /// which window macOS would send a click to, in the hole and in the dark. Not part of
        /// the E2E suite: another app's window in front would take the click there.
        static func verifySpotlight(_ id: String, app: AppState) async {
            app.navigate(to: .dashboard)
            if id.hasSuffix("-small") { resizeMainWindow(to: CGSize(width: 720, height: 520)) }
            try? await Task.sleep(for: .milliseconds(1200))
            guard let main = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) else { return }
            let items = main.toolbar?.visibleItems?.map { item in
                "\(item.itemIdentifier.rawValue)=\(item.view.map { NSStringFromRect($0.bounds) } ?? "no view")"
            }
            signal("[spotlight] window=\(main.frame) items=\(items ?? [])")
            spotlight.show(over: main) { [weak main] in main?.toolbarItemFrame("server.start") }
            try? await Task.sleep(for: .milliseconds(600))
            guard let button = main.toolbarItemFrame("server.start"), let overlay = spotlight.window else {
                signal("[spotlight] FAIL no frame for server.start")
                return
            }
            let hit = { (point: CGPoint) in NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) }
            let inHole = hit(CGPoint(x: button.midX, y: button.midY))
            let inDark = hit(CGPoint(x: main.frame.midX, y: main.frame.midY))
            let inBar = hit(CGPoint(x: main.frame.midX, y: main.frame.maxY - 20))
            signal(
                "[spotlight] button=\(button) main=\(main.windowNumber) overlay=\(overlay.windowNumber) "
                    + "hole→\(inHole) dark→\(inDark) titlebar→\(inBar)")
            signal(
                inHole == main.windowNumber && inDark == overlay.windowNumber && inBar == overlay.windowNumber
                    ? "[spotlight] PASS" : "[spotlight] FAIL click routing")
        }

        /// ONBOARDING-tour-<page>[-late]: a page of the welcome tour over the dimmed desktop. "late"
        /// waits, so that a recording has begun before the page comes in. ONBOARDING-tour-walk goes
        /// through all of them with the Return key; ONBOARDING-tour-film-late plays the opening film first.
        /// ONBOARDING-tour-full plays the film and then every page's loop to its end (about 140 s),
        /// for scripts/lib/tour-record.swift, which it waits for.
        /// ONBOARDING-tour-popover clicks an AI on the models' page. "-reduced" at the end turns Reduce Motion on.
        /// "-topleft" and "-bottomright" put the pointer in that corner of every icon.
        /// ONBOARDING-tour-ending presses "Get Started" and is recorded until the icon has landed.
        static func showTourPage(_ id: String) {
            if BackgroundRun.isRequested(ProcessInfo.processInfo.environment) { stage.level = .normal }
            // "ai" is the assistant's page: an ID that ends in "-assistant" opens the panel.
            let short = id.replacing("ONBOARDING-tour-", with: "").replacing("-late", with: "")
                .replacing("-reduced", with: "").replacing("-topleft", with: "").replacing("-bottomright", with: "")
            let corner: UnitPoint? =
                id.contains("-topleft") ? .topLeading : id.contains("-bottomright") ? .bottomTrailing : nil
            let pages = ["ai": TourPage.assistant, "popover": .models]
            let name = pages[short]?.rawValue ?? short
            let walks = name == "walk"
            let playsAll = name == "full"
            stage.present(
                onEscape: { stage.dismiss() },
                view: {
                    TourPageCapture(
                        page: TourPage(rawValue: name) ?? .welcome, playsFilm: name == "film" || playsAll,
                        delay: playsAll ? 6 : walks || id.hasSuffix("-late") ? 4 : 0
                    ) {
                        stage.dismiss()
                    }
                    .environment(\._accessibilityReduceMotion, id.hasSuffix("-reduced"))
                    .environment(\.glassScriptedPointer, corner)
                })
            if short == "popover" { Task { await openModels() } }
            if playsAll, let window = stage.stageWindow {
                // The films turn toward the pointer; two recordings should differ in nothing else.
                window.ignoresMouseEvents = true
                // Mission Control and other Spaces, used meanwhile, leave the window where it is.
                window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
                for other in NSApp.windows where other !== window && other.isVisible { other.orderOut(nil) }
                Task { await film(window.frame) { await walk(after: 6 + TourOpening.duration + 4, stay: longStay) } }
            } else if walks {
                Task { await walk(after: 6.5) { _ in 2.4 } }
            }
        }

        /// The app's own tour from its last page on, as after "Get Started".
        static func showTourEnding() async {
            guard let onboarding else { return signal("[tour] FAIL no coordinator") }
            openTour(onboarding, .ready)
            guard let window = onboarding.tourWindow else { return signal("[tour] FAIL no tour window") }
            window.ignoresMouseEvents = true
            stage.level = window.level
            await film(window.frame) {
                try? await Task.sleep(for: .seconds(4.5))
                signal("[tour] press \(CACurrentMediaTime())")
                pressReturn()
                _ = await waitForCaptureCondition(attempts: 60) { !onboarding.showsTour }
                signal("[tour] landed \(CACurrentMediaTime())")
                try? await Task.sleep(for: .seconds(1.2))
            }
        }

        private static func walk(after start: Double, stay: (TourPage) -> Double) async {
            try? await Task.sleep(for: .seconds(start))
            for (page, next) in zip(TourPage.allCases, TourPage.allCases.dropFirst()) {
                signal("[tour] leaves \(page.rawValue)")
                pressReturn()
                try? await Task.sleep(for: .seconds(stay(next)))
            }
        }

        /// Long enough for the longest loop (15 s) to play once.
        private static func longStay(on page: TourPage) -> Double { page.exhibit == .film(page) ? 16.5 : 4 }

        /// Clicks Claude and reports the popover's window, for `screencapture -l`.
        private static func openModels() async {
            try? await Task.sleep(for: .seconds(2.5))
            guard
                let window = NSApp.windows.first(where: {
                    $0.isVisible && $0.styleMask == .borderless && $0.level == stage.level
                }),
                let button = await find("Claude", in: window, { buttons("Claude", in: window).first })
            else { return signal("[tour] FAIL nothing to click") }
            let pointer = FilmPointer(over: window, at: button.pressPoint)
            await pointer.click()
            try? await Task.sleep(for: .seconds(1.2))
            pointer.close()
            for popover in NSApp.windows where popover.isVisible && popover.className.contains("Popover") {
                signal(
                    "[tour] popover \(popover.windowNumber) frame=\(popover.frame) level=\(popover.level.rawValue) "
                        + "stage=\(window.level.rawValue) button=\(button)")
            }
        }

        private static func pressReturn() {
            guard
                let window = NSApp.windows.first(where: {
                    $0.isVisible && $0.styleMask == .borderless && $0.level == stage.level
                })
            else { return signal("[tour] FAIL no tour window") }
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                guard
                    let event = NSEvent.keyEvent(
                        with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: window.windowNumber, context: nil, characters: "\r",
                        charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)
                else { continue }
                if type == .keyDown, window.performKeyEquivalent(with: event) { return }
                window.sendEvent(event)
            }
        }

        /// ONBOARDING-stage[-scene]: the dimmed desktop with GlassIntroKit's pages.
        /// ONBOARDING-stage-hide also hides and shows the app, and checks that nothing is left
        /// on the desktop. It brings the app to the front, so it is not part of the E2E suite.
        static func verifyStage(_ id: String) async {
            if BackgroundRun.isRequested(ProcessInfo.processInfo.environment) { stage.level = .normal }
            stage.present(
                onEscape: { stage.dismiss() },
                view: { StageSample(startsWithScene: id.hasSuffix("-scene")) { stage.dismiss() } })
            let visible = {
                NSApp.windows.filter { window in
                    window.isVisible && window.styleMask == .borderless && window.level == stage.level
                }.count
            }
            signal("[stage] screens=\(NSScreen.screens.count) shown=\(visible())")
            guard id.hasSuffix("-hide") else { return }
            try? await Task.sleep(for: .seconds(1))
            NSApp.hide(nil)
            try? await Task.sleep(for: .seconds(1))
            signal("[stage] hidden: active=\(NSApp.isActive) shown=\(visible())")
            // Like a click on the Dock icon: macOS may refuse an app that activates itself.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            try? await Task.sleep(for: .seconds(1))
            signal("[stage] back: active=\(NSApp.isActive) shown=\(visible())")
            stage.dismiss()
            signal("[stage] dismissed: shown=\(visible())")
        }
    }

    /// A recording has no transparent parts, so the dimming is solid here.
    private struct TourPageCapture: View {
        let page: TourPage
        let playsFilm: Bool
        let delay: Double
        let onClose: () -> Void
        @State private var starts = false

        var body: some View {
            ZStack {
                DesktopStage.dimmingColor.ignoresSafeArea()
                if starts { WelcomeTourPages(startsAt: page, playsFilm: playsFilm, onClose: onClose) }
            }
            .task {
                try? await Task.sleep(for: .seconds(delay))
                CaptureState.signal("[tour] starts \(CACurrentMediaTime())")
                starts = true
            }
        }
    }

    /// GlassIntroKit's own pages, to see that the ported engine and its shader draw.
    private struct StageSample: View {
        let startsWithScene: Bool
        let onEnd: () -> Void
        @State private var isPlaying = true

        var body: some View {
            // Glass needs something behind it: over a clear window it is almost black.
            RadialGradient(
                colors: [.blue.opacity(0.75), .indigo.opacity(0.35), .clear], center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 0, endRadius: 620
            )
            .glassIntro(intro, isPresented: $isPlaying)
            .onChange(of: isPlaying) { _, plays in if !plays { onEnd() } }
        }

        private var intro: GlassIntro {
            let scene = GlassIntroPage.scene("Metal", message: "The ray-marched scene.")
            let greeting = GlassIntroPage.greeting(
                "Welcome to MC-Vector", message: "Let’s get your server running.")
            var intro = GlassIntro(
                appName: "MC-Vector", mark: .symbol("server.rack", color: .green),
                pages: startsWithScene ? [scene, greeting] : [greeting, scene],
                finale: [])
            intro.showsBackdrop = false
            return intro
        }
    }
#endif
