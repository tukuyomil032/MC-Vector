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
#endif
