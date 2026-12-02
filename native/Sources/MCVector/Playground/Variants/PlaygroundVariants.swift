// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import Observation
    import SwiftUI

    /// A candidate design with a short name, picked by name in the Playground.
    protocol PlaygroundVariant: CaseIterable, Identifiable, Hashable where AllCases: RandomAccessCollection {
        var title: String { get }
    }

    extension PlaygroundVariant where Self: RawRepresentable, RawValue == String {
        var id: String { rawValue }
    }

    /// Where the Files actions live and in what order.
    enum ToolbarVariant: String, PlaygroundVariant {
        case own, standard, finder, finderPlus, compact, allButtons, inline

        var title: String {
            switch self {
            case .own: playgroundText("自前", "Own")
            case .standard: playgroundText("標準", "Standard")
            case .finder: "Finder"
            case .finderPlus: "Finder+"
            case .compact: playgroundText("省スペース", "Compact")
            case .allButtons: playgroundText("全部ボタン", "All Buttons")
            case .inline: playgroundText("今の改良", "Inline")
            }
        }

        var summary: String {
            switch self {
            case .own:
                playgroundText(
                    "GlassKit で描いたバー。動きは自作。右クリックで自前のカスタマイズ（直接ドラッグ、重ねる、選んでまとめる）",
                    "GlassKit's own bar; right-click to customize (drag, stack, select)")
            case .standard:
                playgroundText(
                    "窓の標準ツールバー。グループの間にスペース。macOS のカスタマイズで区切りを足し引き",
                    "The window toolbar with spaces between groups; macOS customization")
            case .finder:
                playgroundText(
                    "左端に ‹ › ⌃。表示、グループ、＋、…（操作）、ゴミ箱、Finder、右端に検索",
                    "‹ › ⌃ on the left; view, group, +, … (actions), trash, Finder; search on the right")
            case .finderPlus:
                playgroundText("Finder に、サーバーの操作（▶ ↻ ■ ⚙）を足したもの", "Finder plus the server actions (▶ ↻ ■ ⚙)")
            case .compact:
                playgroundText(
                    "表示、グループ、隠しファイルを「表示▾」1つにまとめる", "View, grouping and hidden files in one View ▾ menu")
            case .allButtons:
                playgroundText(
                    "…にまとめず、名前の変更、複製、移動、圧縮もいつも置く（選んでへん間は灰色）",
                    "Rename, duplicate, move and compress as their own buttons, grayed out with nothing selected")
            case .inline:
                playgroundText(
                    "窓のツールバーやなく、今の2段目のバーのまま。出し入れせず灰色にする",
                    "Stays in the bar under the window toolbar; buttons gray out instead of appearing")
            }
        }
    }

    /// How the filter of the current folder shows.
    enum SearchVariant: String, PlaygroundVariant {
        case fixed, hover, expand, findBar

        var title: String {
            switch self {
            case .fixed: playgroundText("固定", "Fixed")
            case .hover: playgroundText("ホバー", "Hover")
            case .expand: playgroundText("展開", "Expand")
            case .findBar: playgroundText("⌘Fバー", "Find Bar")
            }
        }

        var summary: String {
            switch self {
            case .fixed: playgroundText("右端にいつも検索欄。⌘F で入る", "Always a field on the right; ⌘F focuses it")
            case .hover:
                playgroundText("虫めがねに載せると、下に吹き出しで欄が出る", "Hovering the magnifier shows the field in a popover")
            case .expand: playgroundText("虫めがねを押すか ⌘F で、その場で欄に広がる", "Clicking it or ⌘F widens it into a field")
            case .findBar: playgroundText("普段は出さへん。⌘F で一覧の上に帯が出る", "Nothing until ⌘F opens a bar above the list")
            }
        }
    }

    /// The symbol of "Open in Finder".
    enum FinderIconVariant: String, PlaygroundVariant {
        case real, arrow, folder

        var title: String {
            switch self {
            case .real: playgroundText("本物", "Finder")
            case .arrow: playgroundText("矢印", "Arrow")
            case .folder: playgroundText("今", "Folder")
            }
        }
    }

    /// How the current folder's path shows.
    enum PathVariant: String, PlaygroundVariant {
        case pathBar, title, titleMenu, crumbs

        var title: String {
            switch self {
            case .pathBar: playgroundText("下の帯", "Path Bar")
            case .title: playgroundText("タイトル", "Title")
            case .titleMenu: playgroundText("タイトル▾", "Title Menu")
            case .crumbs: playgroundText("今の改良", "Crumbs")
            }
        }

        var summary: String {
            switch self {
            case .pathBar:
                playgroundText(
                    "一覧の下に小さいパスの帯。押すと飛ぶ。すべて選択と ☆ もここ",
                    "A small path bar under the list; select all and ☆ live there")
            case .title: playgroundText("窓のタイトルが今のフォルダ名。パスは出さへん", "The window title is the folder; no path")
            case .titleMenu:
                playgroundText("タイトルを押すと上の階層がメニューで出る", "Clicking the title lists the enclosing folders")
            case .crumbs:
                playgroundText("今のパンくずのまま。折り返さず、長いと真ん中を…", "Today's crumbs, one line, middle folders as …")
            }
        }
    }

    /// The look of the ⌘K command palette.
    enum PaletteVariant: String, PlaygroundVariant {
        case tauri, spotlight, raycast, sheet

        var title: String {
            switch self {
            case .tauri: "Tauri"
            case .spotlight: "Spotlight"
            case .raycast: "Raycast"
            case .sheet: playgroundText("シート", "Sheet")
            }
        }

        var summary: String {
            switch self {
            case .tauri: playgroundText("真ん中のカード。後ろを暗くする", "A centered card over a dimmed window")
            case .spotlight:
                playgroundText("上寄りに浮かぶ細長い欄。打つと候補が伸びる", "A floating bar near the top; results grow as you type")
            case .raycast:
                playgroundText("大きめのカード。右に選んだ項目の説明", "A larger card with the selected item's detail on the right")
            case .sheet: playgroundText("macOS 標準のシート", "A standard macOS sheet")
            }
        }
    }

    /// How the Finder-style Files toolbar is built.
    enum FinderHostVariant: String, PlaygroundVariant {
        case standard, own

        var title: String {
            switch self {
            case .standard: playgroundText("標準", "Standard")
            case .own: playgroundText("自前", "Own")
            }
        }

        var summary: String {
            switch self {
            case .standard:
                playgroundText(
                    "macOS 標準のツールバー。Finder と同じ部品と、標準のカスタマイズ（右クリック）",
                    "macOS's own toolbar: Finder's parts and the standard customization (right-click)")
            case .own:
                playgroundText(
                    "GlassKit のバーを Finder の大きさで。押すと伸びる動き。右クリックで自前の編集",
                    "GlassKit's bars at Finder's sizes, with the press motion; right-click opens its editor")
            }
        }
    }

    /// How the Plugins header lines up.
    enum PluginsHeaderVariant: String, PlaygroundVariant {
        case sourcesBelow, stretch, oneRow, sourceMenu

        var title: String {
            switch self {
            case .sourcesBelow: playgroundText("下段に配布元", "Sources Below")
            case .stretch: playgroundText("検索を伸ばす", "Stretch")
            case .oneRow: playgroundText("1段", "One Row")
            case .sourceMenu: playgroundText("配布元メニュー", "Source Menu")
            }
        }

        var summary: String {
            switch self {
            case .sourcesBelow:
                playgroundText("上の段は切り替えと件数。下の段に配布元、検索、カテゴリ、並び替え", "Sources move to the second row")
            case .stretch: playgroundText("2段のまま、検索欄を伸ばして右端をそろえる", "Two rows; the search field stretches")
            case .oneRow: playgroundText("全部1段。狭いと2段に折り返す", "One row; wraps to two when narrow")
            case .sourceMenu: playgroundText("配布元を検索欄の左の小さいメニューにする", "The source becomes a menu left of search")
            }
        }
    }

    /// How held glass moves (GlassKit's GlassPressStyle).
    enum PressVariant: String, PlaygroundVariant {
        case system, spring, shader

        var title: String {
            switch self {
            case .system: playgroundText("標準", "System")
            case .spring: playgroundText("ばね", "Spring")
            case .shader: playgroundText("シェーダー", "Shader")
            }
        }

        var summary: String {
            switch self {
            case .system: playgroundText("Apple の glass だけ（比べるため）", "Only Apple's glass (for comparison)")
            case .spring:
                playgroundText(
                    "押すとふくらんで光る。引っぱると伸びる。離すと一度縮む", "Swells and glows; stretches when dragged; dips on release")
            case .shader:
                playgroundText(
                    "ばねに Metal を足す。中身が引いた方へ曲がり、縁の色がにじみ、引いた側の縁が光る（アプリ全体に効く）",
                    "Spring plus Metal: contents bend, colors split at the rim, the pulled rim lights (app-wide)")
            }
        }

        var style: GlassPressStyle {
            switch self {
            case .system: .system
            case .spring: .spring
            case .shader: .shader
            }
        }

        /// The app-wide choice saved under MCVectorApp.pressStyleKey.
        static var saved: PressVariant {
            PressVariant(rawValue: UserDefaults.standard.string(forKey: MCVectorApp.pressStyleKey) ?? "") ?? .spring
        }
    }

    /// Who melts and tears glass (GlassKit's GlassMeltStyle).
    enum MeltVariant: String, PlaygroundVariant {
        case apple, custom

        var title: String {
            switch self {
            case .apple: "Apple"
            case .custom: playgroundText("自作", "Custom")
            }
        }

        var summary: String {
            switch self {
            case .apple:
                playgroundText(
                    "GlassEffectContainer に任せる（macOS 15 ではくっつかへん）", "GlassEffectContainer (no melting on macOS 15)")
            case .custom:
                playgroundText(
                    "ぼかしてしきい値で切る形。首の太さやちぎれ方を GlassKit で決める", "A metaball mask GlassKit tunes")
            }
        }

        var style: GlassMeltStyle { self == .apple ? .system : .custom }
    }

    /// The Files sample window's state, shared with the Playground's controls.
    @MainActor
    @Observable
    final class PlaygroundFilesState {
        static let shared = PlaygroundFilesState()

        var toolbar: ToolbarVariant = .own
        /// The Finder-style toolbar window's host.
        var finderHost: FinderHostVariant = .standard
        var search: SearchVariant = .expand
        /// Who melts the Own bar's glass (Apple keeps Apple's shapes; only the motion is ours).
        var ownMelt: MeltVariant = .apple
        /// Bumped by captures to open the Own bar's customization.
        var ownCustomizeRequest = 0
        var finderIcon: FinderIconVariant = .real
        var path: PathVariant = .pathBar
        var selection: PlaygroundState.Selection = .none
        var isDark = true

        var viewMode = "list"
        var grouping = "none"
        var showsHidden = false
        var query = ""
        /// The folder shown, from the server root.
        var folder = ["libraries", "ca", "spottedleaf", "concurrentutil", "0.0.7"]
        /// The sample window's width: the toolbars fold views into a menu and
        /// move buttons into » as it narrows, as Finder does.
        var windowWidth: CGFloat = 1100
    }
#endif
