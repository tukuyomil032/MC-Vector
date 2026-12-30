// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Observation
import SwiftUI

/// Opens the welcome tour over the desktop and remembers that it was shown.
@MainActor
@Observable
final class OnboardingCoordinator {
    private(set) var showsTour = false
    /// The About page scrolls up to its icon: the tour's is about to land on it.
    private(set) var isLanding = false
    /// The About page's icon stays away until the one that flies there has arrived.
    private(set) var hidesLandingIcon = false
    /// The About page's icon, while that page is open.
    @ObservationIgnored weak var landingView: NSView?
    /// The tour's end leaves the Settings window on its page then.
    @ObservationIgnored var settingsHaveUnsavedEdits = false
    #if DEBUG
        /// Stands in for the Mac's Reduce Motion, so that the checks see both on every Mac.
        @ObservationIgnored var scriptedReduceMotion: Bool?
    #endif
    @ObservationIgnored private var flow: TourFlow?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private let stage = DesktopStage()
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let isAutomated: Bool
    @ObservationIgnored private let isSupported: Bool

    init(
        defaults: UserDefaults = .standard, isSupported: Bool = OnboardingRules.supportsTour,
        isAutomated: Bool = OnboardingRules.isAutomated(
            environment: ProcessInfo.processInfo.environment, arguments: CommandLine.arguments)
    ) {
        self.defaults = defaults
        self.isSupported = isSupported
        self.isAutomated = isAutomated
        #if DEBUG
            if BackgroundRun.isRequested(ProcessInfo.processInfo.environment) { stage.level = .normal }
        #endif
    }

    /// The window with the tour, for the checks that click through it.
    var tourWindow: NSWindow? { stage.stageWindow }

    var opensTourAtLaunch: Bool {
        OnboardingRules.opensTour(
            seen: defaults.integer(forKey: OnboardingRules.tourVersionKey), isSupported: isSupported,
            isAutomated: isAutomated)
    }

    /// `hasServers` decides what the last page says next. `openAbout` opens Settings › About, where
    /// the tour ends. `page` starts there, without the film.
    func showTour(
        hasServers: Bool, updater: AppUpdater, assistant: AssistantPresentation, startsAt page: TourPage? = nil,
        openAbout: @escaping () -> Void
    ) {
        guard !showsTour else { return }
        showsTour = true
        let flow = TourFlow(page: page ?? .welcome, hasServers: hasServers)
        flow.filmIsOver = page != nil
        self.flow = flow
        let preferences = TourPreferences(
            store: .app(updater: updater), editor: .shared, assistant: assistant.settingsModel)
        stage.present(
            onEscape: { [weak self] in self?.leaveTour(to: nil) },
            view: {
                let tour = WelcomeTourView(
                    flow: flow, preferences: preferences,
                    onFinish: { [weak self] in self?.leaveTour(to: openAbout) },
                    onSkip: { [weak self] in self?.leaveTour(to: nil) },
                    onClose: { [weak self] in self?.leaveTour(to: nil) })
                #if DEBUG
                    tour.environment(\._accessibilityReduceMotion, reducesMotion)
                #else
                    tour
                #endif
            })
    }

    private var reducesMotion: Bool {
        #if DEBUG
            if let scriptedReduceMotion { return scriptedReduceMotion }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// Watched to the end, skipped or closed: it does not open by itself again. Quitting the app
    /// in the middle leaves it for the next launch.
    func endTour() {
        remember()
        stage.dismiss()
        tourIsGone()
    }

    /// The desktop comes back. After the last page (`openAbout`) the icon also jumps to the About
    /// page and becomes the one there; when it cannot, the tour only fades.
    private func leaveTour(to openAbout: (() -> Void)?) {
        guard showsTour, ending == nil else { return }
        remember()
        flow?.leave()
        stage.startLeaving { [weak self] in self?.tourIsGone() }
        let flies = Self.flies(reduceMotion: reducesMotion, hasUnsavedEdits: settingsHaveUnsavedEdits)
        ending = Task {
            if let openAbout, flies {
                isLanding = true
                openAbout()
                if let landing = await findLanding() {
                    await fly(to: landing)
                } else {
                    await fade()
                }
            } else {
                await fade()
            }
            if !Task.isCancelled { stage.dismiss() }
        }
    }

    /// Whether the icon may jump to the About page at the end.
    nonisolated static func flies(reduceMotion: Bool, hasUnsavedEdits: Bool) -> Bool {
        !reduceMotion && !hasUnsavedEdits
    }

    private func fade() async {
        stage.lift(keepsView: false, front: isLanding ? landingView?.window : nil)
        try? await Task.sleep(for: .seconds(DesktopStage.liftDuration))
    }

    private func fly(to landing: TourLanding) async {
        flow?.fly(to: landing)
        hidesLandingIcon = true
        // The desktop comes back as the icon jumps off.
        try? await Task.sleep(for: .seconds(TourEnding.crouch))
        guard !Task.isCancelled else { return }
        stage.lift(keepsView: true, front: landingView?.window)
        try? await Task.sleep(for: .seconds(TourEnding.duration - TourEnding.crouch))
        guard !Task.isCancelled else { return }
        // Both are drawn in the same place for a moment, so that no frame is without an icon.
        hidesLandingIcon = false
        try? await Task.sleep(for: .milliseconds(60))
    }

    /// The About page's icon once it has stopped moving; nil after a second, or on another screen.
    private func findLanding() async -> TourLanding? {
        var last: TourLanding?
        var still = 0
        for _ in 0..<33 {
            try? await Task.sleep(for: .milliseconds(30))
            guard !Task.isCancelled else { return nil }
            stage.stayInFront()
            let found = currentLanding()
            still = found != nil && found == last ? still + 1 : 0
            last = found
            if still >= 4 { return found }
        }
        return nil
    }

    private func currentLanding() -> TourLanding? {
        guard let view = landingView, let window = view.window, window.isVisible, let stageWindow = stage.stageWindow,
            window.screen?.displayID == stageWindow.screen?.displayID
        else { return nil }
        let icon = window.convertToScreen(view.convert(view.bounds, to: nil))
        guard icon.width > 1, window.frame.contains(icon) else { return nil }
        return TourLanding(icon: icon, window: window.frame, stage: stageWindow.frame)
    }

    private func remember() {
        // Automated runs share the defaults of the person whose Mac they run on.
        if !isAutomated { defaults.set(OnboardingRules.tourVersion, forKey: OnboardingRules.tourVersionKey) }
    }

    private func tourIsGone() {
        ending?.cancel()
        ending = nil
        flow = nil
        isLanding = false
        hidesLandingIcon = false
        showsTour = false
    }
}
