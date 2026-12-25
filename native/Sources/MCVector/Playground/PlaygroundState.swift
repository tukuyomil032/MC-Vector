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
        case appMotion, finderToolbar, filesWindow, palette, assistant, icons, iconsList

        var id: String { rawValue }

        var title: String {
            switch self {
            case .appMotion: playgroundText("全体の動き", "App-Wide Motion")
            case .finderToolbar: playgroundText("Finder 風ツールバー", "Finder-Style Toolbar")
            case .filesWindow: playgroundText("ファイル画面のツールバー", "Files Toolbar")
            case .palette: playgroundText("⌘K パレット", "⌘K Palette")
            case .assistant: playgroundText("AI アシスタント", "AI Assistant")
            case .icons: playgroundText("アイコン", "Icons")
            case .iconsList: playgroundText("アイコン（一覧）", "Icons in a List")
            }
        }

        var symbol: String {
            switch self {
            case .appMotion: "rectangle.stack"
            case .finderToolbar: "menubar.rectangle"
            case .filesWindow: "macwindow"
            case .palette: "command"
            case .assistant: "sparkles"
            case .icons: "square.grid.3x3"
            case .iconsList: "list.bullet.rectangle"
            }
        }
    }

    /// What the samples show; kept while switching parts.
    @MainActor
    @Observable
    final class PlaygroundState {
        var part: PlaygroundPart = .appMotion
        /// Bumped to (re)start the autoplay.
        var autoplayRun = 0
        /// Captures play it several times, so one whole run lands in the recording.
        var autoplayRepeats = 1
        var palette: PaletteVariant = .tauri
        var isPaletteOpen = false
        var isDark = true
        var reducesMotion = false
        var forcesFallback = false
        var slowdown: Double = 1

        var iconSize = 32.0
        var iconStyle: FileIconStyle = .color

        /// What is selected in the Files sample.
        enum Selection: String, CaseIterable, Identifiable {
            case none, one, many, zip, busy
            var id: String { rawValue }

            var title: String {
                switch self {
                case .none: playgroundText("無し", "None")
                case .one: playgroundText("1つ", "One")
                case .many: playgroundText("複数", "Several")
                case .zip: playgroundText("zip だけ", "Zip only")
                case .busy: playgroundText("処理中", "Busy")
                }
            }
        }

        var appearance: GlassAppearance {
            GlassAppearance(forcesFallback: forcesFallback, slowdown: slowdown, reducesMotion: reducesMotion)
        }
    }
#endif
