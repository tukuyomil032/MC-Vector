// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Added modified-version attribution; retained chat presentation. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

@available(macOS 26, *)
extension Font {
    /// A text style in the conversation's own weight, so the chat reads as the app's type
    /// and not a second scale. The app-wide zoom scales the window, not the type.
    static func chat(_ style: Font.TextStyle, weight: Font.Weight? = nil, design: Font.Design = .default) -> Font {
        let resolvedWeight = weight ?? (style == .headline ? .semibold : nil)
        let font = Font.system(style, design: design)
        return resolvedWeight.map { font.weight($0) } ?? font
    }
}
