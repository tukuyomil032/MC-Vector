// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import Observation
    import SwiftUI

    /// Debug-only text in the app language; the Playground is a developer tool,
    /// so its words stay here instead of the string catalog.
    func playgroundText(_ ja: String, _ en: String) -> String {
        L10n.language == "ja" ? ja : en
    }

    extension Notification.Name {
        /// Opens the UI Playground window (capture states post it).
        static let openPlayground = Notification.Name("MCVector.openPlayground")
    }

    /// The parts listed on the left of the UI Playground.
    enum PlaygroundPart: String, CaseIterable, Identifiable {
        case edgeGlow, tourHaptics, pluginsTabs, whatsNew, welcomeTour, cardTilt, sidebarBlur, appMotion, filesWindow
        case palette, assistant

        var id: String { rawValue }

        var title: String {
            switch self {
            case .edgeGlow: playgroundText("オンボーディングの縁の光", "Onboarding Edge Light")
            case .tourHaptics: playgroundText("オンボーディングの触覚", "Onboarding Taps")
            case .pluginsTabs: playgroundText("導入済み画面への動き", "Installed Tab Motion")
            case .whatsNew: playgroundText("新機能の紹介", "What’s New")
            case .welcomeTour: playgroundText("ようこそツアー", "Welcome Tour")
            case .cardTilt: playgroundText("プラグインカードの傾き", "Plugin Card Tilt")
            case .sidebarBlur: playgroundText("サイドバーのぼかし", "Sidebar Blur")
            case .appMotion: playgroundText("全体の動き", "App-Wide Motion")
            case .filesWindow: playgroundText("ファイル画面", "Files View")
            case .palette: playgroundText("⌘K パレット", "⌘K Palette")
            case .assistant: playgroundText("AI アシスタント", "AI Assistant")
            }
        }

        var symbol: String {
            switch self {
            case .edgeGlow: "rays"
            case .tourHaptics: "hand.tap"
            case .pluginsTabs: "arrow.left.arrow.right"
            case .whatsNew: "gift"
            case .welcomeTour: "hand.wave"
            case .cardTilt: "rotate.3d"
            case .sidebarBlur: "sidebar.left"
            case .appMotion: "rectangle.stack"
            case .filesWindow: "macwindow"
            case .palette: "command"
            case .assistant: "sparkles"
            }
        }
    }

    /// What the samples show; kept while switching parts.
    @MainActor
    @Observable
    final class PlaygroundState {
        var part: PlaygroundPart = .edgeGlow
        /// Bumped by captures to open the new features.
        var whatsNewRun = 0
        /// Bumped to (re)start the autoplay.
        var autoplayRun = 0
        /// Captures play it several times, so one whole run lands in the recording.
        var autoplayRepeats = 1
        var sidebarBlur: SidebarBlurVariant = .long
        /// The Playground window's own sidebar.
        var columnVisibility: NavigationSplitViewVisibility = .all
        var palette: PaletteVariant = .tauri
        /// One light for each style, so that all of them can answer at once.
        let tourGlows: [EdgeGlow]
        let tourHaptics = TourHaptics()
        var glowStyle = TourGlowStyle.bulge
        var glowTuning = TourGlowTuning() { didSet { for glow in tourGlows { glow.tuning = glowTuning } } }
        var glowColoring = EdgeGlow.Coloring.even { didSet { for glow in tourGlows { glow.coloring = glowColoring } } }
        var glowRadius = 24.0
        var isPaletteOpen = false
        var isDark = true
        var reducesMotion = false
        var forcesFallback = false
        var slowdown: Double = 1

        init() {
            let now = Date.now
            tourGlows = TourGlowStyle.allCases.map { EdgeGlow(style: $0, began: now) }
        }

        var tourGlow: EdgeGlow { tourGlows.first { $0.style == glowStyle } ?? tourGlows[0] }

        var appearance: GlassAppearance {
            GlassAppearance(forcesFallback: forcesFallback, slowdown: slowdown, reducesMotion: reducesMotion)
        }
    }
#endif
