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
        case glassMotion, tearOff, breadcrumbs, appMotion, finderToolbar, filesWindow, palette, assistant
        case morphingBar, segmented, search, choice, buttons, textField, numbers, icons, iconsList

        var id: String { rawValue }

        var title: String {
            switch self {
            case .glassMotion: playgroundText("ガラスの動き", "Glass Motion")
            case .tearOff: playgroundText("ちぎれるボタン", "Tear-Off Button")
            case .breadcrumbs: playgroundText("パンくずとへこみ", "Breadcrumbs and Dents")
            case .appMotion: playgroundText("全体の動き", "App-Wide Motion")
            case .finderToolbar: playgroundText("Finder 風ツールバー", "Finder-Style Toolbar")
            case .filesWindow: playgroundText("ファイル画面のツールバー", "Files Toolbar")
            case .palette: playgroundText("⌘K パレット", "⌘K Palette")
            case .assistant: playgroundText("AI アシスタント", "AI Assistant")
            case .morphingBar: playgroundText("形が変わるバー", "Morphing Bar")
            case .segmented: playgroundText("滑る切り替え", "Sliding Switch")
            case .search: playgroundText("検索欄", "Search Field")
            case .choice: playgroundText("選ぶ吹き出し", "Choice Popover")
            case .buttons: playgroundText("ボタン", "Buttons")
            case .textField: playgroundText("入力欄", "Text Field")
            case .numbers: playgroundText("数字", "Numbers")
            case .icons: playgroundText("アイコン", "Icons")
            case .iconsList: playgroundText("アイコン（一覧）", "Icons in a List")
            }
        }

        var symbol: String {
            switch self {
            case .glassMotion: "drop"
            case .tearOff: "drop.degreesign"
            case .breadcrumbs: "chevron.forward.2"
            case .appMotion: "rectangle.stack"
            case .finderToolbar: "menubar.rectangle"
            case .filesWindow: "macwindow"
            case .palette: "command"
            case .assistant: "sparkles"
            case .morphingBar: "rectangle.3.group"
            case .segmented: "slider.horizontal.below.rectangle"
            case .search: "magnifyingglass"
            case .choice: "list.bullet.circle"
            case .buttons: "button.horizontal"
            case .textField: "character.cursor.ibeam"
            case .numbers: "number"
            case .icons: "square.grid.3x3"
            case .iconsList: "list.bullet.rectangle"
            }
        }
    }

    /// What the samples show; kept while switching parts.
    @MainActor
    @Observable
    final class PlaygroundState {
        var part: PlaygroundPart = .glassMotion
        /// The app-wide motion (MCVectorApp.pressStyleKey): switching it here
        /// switches every window, so it can be tried on the real screens.
        var press: PressVariant = .saved {
            didSet { UserDefaults.standard.set(press.style.rawValue, forKey: MCVectorApp.pressStyleKey) }
        }
        var melt: MeltVariant = .apple
        var crumbLook: CrumbLookVariant = .glass
        var dropDent = true
        var isSearchScreen = false
        var isEditorScreen = false
        var splitsTrash = false
        /// Presses played by the Glass Motion sample's autoplay.
        var iosPress: GlassScriptedPress?
        var filesPress: GlassScriptedPress?
        /// Bumped to (re)start the autoplay.
        var autoplayRun = 0
        /// Seconds before the autoplay starts (longer for captures, so the recording catches it).
        var autoplayDelay = 0.3
        /// Captures play it several times, so one whole run lands in the recording.
        var autoplayRepeats = 1
        var palette: PaletteVariant = .tauri
        var isPaletteOpen = false
        var isDark = true
        var reducesMotion = false
        var forcesFallback = false
        var slowdown: Double = 1

        var selection: Selection = .none
        var tab = "browse"
        var source = "modrinth"
        var query = ""
        var category = "all"
        var sort = "relevance"
        var player = ""
        var number = 42.0
        var progress = 0.35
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
