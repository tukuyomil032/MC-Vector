// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import SwiftUI

    extension CaptureState {
        /// Opens the tour as the app does; set by the main window.
        static var openTour: (OnboardingCoordinator, TourPage?) -> Void = { _, _ in }
        /// The app's own coordinator.
        static var onboarding: OnboardingCoordinator?

        /// VERIFY-tour: the ways through and out of the welcome tour, clicked like a person would,
        /// and what the next launch does after each. No setting is touched: they are the person's own.
        /// VERIFY-tour-reduced: the same with Reduce Motion, which has no film and no flying icon.
        /// Neither goes by the Mac's own setting: GitHub's have Reduce Motion on.
        static func verifyTour(app: AppState, isReduced: Bool) async {
            guard OnboardingRules.supportsTour else { return check("the tour needs macOS 26", true, "") }
            buildAccessibilityTree()
            let suite = "com.tukuyomi032.mcvector.verify-tour"
            guard let defaults = UserDefaults(suiteName: suite) else { return check("defaults", false, "none") }
            defer { defaults.removePersistentDomain(forName: suite) }
            for exit in ["skip", "close", "escape", "finish"] {
                defaults.removePersistentDomain(forName: suite)
                let tour = OnboardingCoordinator(defaults: defaults, isAutomated: false)
                tour.scriptedReduceMotion = isReduced
                check("\(exit): opens where it was never shown", tour.opensTourAtLaunch, "does not open")
                openTour(tour, nil)
                guard let window = tour.tourWindow else { return check("\(exit): window", false, "none") }
                switch exit {
                case "skip":
                    await passFilm(in: window, isReduced: isReduced)
                    await walk(tour, in: window)
                    guard let rebuilt = tour.tourWindow else { return check("rebuilt window", false, "none") }
                    // The page comes in once more in the new window, its buttons last.
                    try? await Task.sleep(for: .seconds(2))
                    await click(L10n.t("onboarding.tour.skip"), in: rebuilt, opens: { !tour.showsTour })
                case "close":
                    await click(L10n.t("common.close"), in: window, opens: { !tour.showsTour })
                case "escape":
                    window.cancelOperation(nil)
                    check("escape: goes", await waitForCaptureCondition { !tour.showsTour }, "still there")
                default:
                    await passFilm(in: window, isReduced: isReduced)
                    for page in TourPage.allCases.dropLast() {
                        // Return is what "Next" listens to; its click is checked above.
                        press("\r", keyCode: 36, in: window)
                        let next = TourPage.allCases.drop { $0 != page }.dropFirst().first ?? .ready
                        let arrived = await waitForCaptureCondition {
                            next == .ready
                                ? sees("onboarding.tour.ready.textWithServers", in: window) : shows(next, in: window)
                        }
                        check("page \(next.rawValue)", arrived, "not shown")
                        try? await Task.sleep(for: .milliseconds(300))
                    }
                    await click(L10n.t("onboarding.tour.start"), in: window, opens: { !tour.showsTour })
                }
                check("\(exit): the desktop is clear", !tour.showsTour && tour.tourWindow == nil, "still there")
                let next = OnboardingCoordinator(defaults: defaults, isAutomated: false)
                check("\(exit): stays away at the next launch", !next.opensTourAtLaunch, "opens again")
            }
            await verifyTourFromSettings(app: app, isReduced: isReduced)
        }

        /// Skips the film; with Reduce Motion the first page is there at once.
        private static func passFilm(in window: NSWindow, isReduced: Bool) async {
            let skip = L10n.t("onboarding.tour.skipFilm")
            guard isReduced else { return await click(skip, in: window, opens: { shows(.welcome, in: window) }) }
            let isThere = await waitForCaptureCondition { shows(.welcome, in: window) }
            check("no film", isThere && buttons(skip, in: window).isEmpty, "a film, or no first page")
        }

        /// Goes one page on, back and on again, then loses the windows as when a screen is unplugged.
        private static func walk(_ tour: OnboardingCoordinator, in window: NSWindow) async {
            await click(L10n.t("onboarding.tour.next"), in: window, opens: { shows(.server, in: window) })
            await click(L10n.t("onboarding.tour.back"), in: window, opens: { shows(.welcome, in: window) })
            await click(L10n.t("onboarding.tour.next"), in: window, opens: { shows(.server, in: window) })
            NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: NSApp)
            let isBack = await waitForCaptureCondition {
                guard let rebuilt = tour.tourWindow, rebuilt !== window else { return false }
                return shows(.server, in: rebuilt)
            }
            check("goes on where it was after a screen change", isBack, "another page")
        }

        /// Settings › About has the way back to it, and the icon lands there at the end.
        private static func verifyTourFromSettings(app: AppState, isReduced: Bool) async {
            guard let onboarding else { return check("coordinator", false, "none") }
            onboarding.scriptedReduceMotion = isReduced
            check("never opens by itself in an automated run", !onboarding.opensTourAtLaunch, "opens")
            app.openSettings()
            let settings = {
                NSApp.windows.first { $0.isVisible && $0.identifier?.rawValue == SettingsWindow.windowID }
            }
            guard await waitForCaptureCondition({ settings() != nil }), let window = settings() else {
                return check("settings window", false, "\(NSApp.windows.map { $0.identifier?.rawValue ?? "-" })")
            }
            try? await Task.sleep(for: .seconds(1))
            await click(L10n.t("native.settings.welcomeTour.play"), in: window, opens: { onboarding.showsTour })
            guard let tour = onboarding.tourWindow else { return check("tour from Settings", false, "none") }
            await click(L10n.t("common.close"), in: tour, opens: { !onboarding.showsTour })
            check("Settings is still open", window.isVisible, "closed")
            await verifyLanding(onboarding, on: window, isReduced: isReduced)
        }

        /// The end of the last page: the icon flies, the real one waits for it and is there afterwards.
        /// With Reduce Motion the tour only fades, and the real icon never goes away.
        private static func verifyLanding(
            _ onboarding: OnboardingCoordinator, on settings: NSWindow, isReduced: Bool
        ) async {
            openTour(onboarding, .ready)
            guard let tour = onboarding.tourWindow else { return check("last page", false, "none") }
            var hid = false
            await click(
                L10n.t("onboarding.tour.start"), in: tour,
                opens: {
                    hid = hid || onboarding.hidesLandingIcon
                    return isReduced ? tour.ignoresMouseEvents : hid
                })
            check("clicks go through while the tour leaves", tour.ignoresMouseEvents, "they do not")
            let gone = await waitForCaptureCondition(attempts: 60) {
                hid = hid || onboarding.hidesLandingIcon
                return !onboarding.showsTour
            }
            check(isReduced ? "no icon flew" : "an icon flew", hid != isReduced, "the other")
            check("the icon has landed", gone && !onboarding.hidesLandingIcon, "still on its way")
            check("the desktop is clear after the landing", onboarding.tourWindow == nil, "still there")
            check("Settings is open after the landing", settings.isVisible, "closed")
            let sees = !texts(L10n.t("native.settings.tagline"), in: settings).isEmpty
            check("Settings shows About", sees, "another page")
        }

        /// By the explanation: the headline is a heading in the accessibility tree, not a text.
        private static func shows(_ page: TourPage, in window: NSWindow) -> Bool { sees(page.textKey, in: window) }

        private static func sees(_ key: String, in window: NSWindow) -> Bool {
            !texts(L10n.t(key), in: window).isEmpty
        }

        private static func press(_ characters: String, keyCode: UInt16, in window: NSWindow) {
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
            else { return }
            if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
        }
    }
#endif
