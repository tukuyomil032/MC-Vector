// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy).
// Modified for MC-Vector (2026-12): added; the assistant's mark above a new conversation, drawn from the system's Apple Intelligence symbol. Not the original Droppy Code.

import AIAssistantCore
import AppKit
import SwiftUI

/// The assistant's mark: the Apple Intelligence symbol in its warm-to-cool colours.
public struct AssistantMark: View {
    /// The styles live in the settings (`AssistantSettings.markStyle`).
    public typealias Style = AssistantMarkStyle

    let style: Style
    let size: CGFloat

    public init(style: Style = .gradient, size: CGFloat = 56) {
        self.style = style
        self.size = size
    }

    /// Apple Intelligence's orange, pink, purple and blue, around the symbol.
    static let sweep = AngularGradient(
        colors: [
            Color(red: 1.00, green: 0.62, blue: 0.24), Color(red: 1.00, green: 0.36, blue: 0.55),
            Color(red: 0.73, green: 0.36, blue: 0.98), Color(red: 0.30, green: 0.52, blue: 1.00),
            Color(red: 0.20, green: 0.78, blue: 0.98), Color(red: 1.00, green: 0.62, blue: 0.24),
        ],
        center: .center)

    public var body: some View {
        switch style {
        case .gradient:
            symbol(fill: AnyShapeStyle(Self.sweep), scale: 1)
        case .raised:
            symbol(
                fill: AnyShapeStyle(
                    Self.sweep
                        .shadow(.inner(color: .white.opacity(0.55), radius: size * 0.018, x: 0, y: size * 0.022))
                        .shadow(.inner(color: .black.opacity(0.28), radius: size * 0.03, x: 0, y: -size * 0.03))
                        .shadow(
                            .drop(
                                color: Color(red: 0.45, green: 0.25, blue: 0.85).opacity(0.45), radius: size * 0.09,
                                x: 0, y: size * 0.06))
                ),
                scale: 1)
        case .glassBadge:
            symbol(fill: AnyShapeStyle(Self.sweep), scale: 0.55)
                .frame(width: size, height: size)
                .assistantGlass(.circle)
        case .tile:
            symbol(fill: AnyShapeStyle(.white), scale: 0.58)
                .frame(width: size, height: size)
                .background(Self.sweep, in: .rect(cornerRadius: size * 0.24, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 6, y: 2)
        }
    }

    /// `apple.intelligence` arrived with macOS 15.1; before it the mark falls back to sparkles.
    static let symbolName: String =
        NSImage(systemSymbolName: "apple.intelligence", accessibilityDescription: nil) != nil
        ? "apple.intelligence" : "sparkles"

    private func symbol(fill: AnyShapeStyle, scale: CGFloat) -> some View {
        Image(systemName: Self.symbolName)
            .resizable()
            .scaledToFit()
            .frame(width: size * scale, height: size * scale)
            .foregroundStyle(fill)
            .accessibilityHidden(true)
    }
}
