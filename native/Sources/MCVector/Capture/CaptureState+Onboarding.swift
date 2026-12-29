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
