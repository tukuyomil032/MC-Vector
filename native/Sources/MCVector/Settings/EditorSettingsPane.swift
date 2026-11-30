// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import SwiftUI

/// Settings › Editor: the syntax theme (cards drawn with each theme's own
/// colors), text size, wrapping, invisible characters and suggestions.
struct EditorSettingsPane: View {
    @Bindable private var settings = EditorSettings.shared

    var body: some View {
        Form {
            Section {
                ThemeGrid(selection: $settings.themeID)
                    .id(L10n.t("native.settings.editor.theme"))
            } header: {
                Text(L10n.t("native.settings.editor.theme"))
                    .infoHint(L10n.help("native.settings.editor.theme") ?? "")
            }

            Section(L10n.t("native.settings.editor.text")) {
                EditorTextPreview(settings: settings)
                    .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
                SettingsRow(key: "native.settings.editor.fontSize") {
                    HStack(spacing: 10) {
                        Slider(value: $settings.fontSize, in: EditorSettings.fontSizes, step: 1)
                            .frame(width: 180)
                        Text(verbatim: Self.fontSizeLabel(settings.fontSize))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: settings.fontSize))
                            .animation(Motion.snappy, value: settings.fontSize)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
                toggleRow("native.settings.editor.wrapLines", $settings.wrapLines)
                toggleRow("native.settings.editor.showInvisibles", $settings.showInvisibles)
            }

            Section(L10n.t("native.settings.editor.suggestions")) {
                toggleRow("native.settings.editor.suggestWhileTyping", $settings.suggestWhileTyping)
                toggleRow("native.settings.editor.inlineSuggestions", $settings.inlineSuggestions)
            }
        }
        .formStyle(.grouped)
    }

    /// The slider's value in points, such as "13 pt".
    nonisolated static func fontSizeLabel(_ size: Double) -> String { "\(Int(size)) pt" }

    private func toggleRow(_ key: String, _ isOn: Binding<Bool>) -> some View {
        SettingsRow(key: key) {
            Toggle(L10n.t(key), isOn: isOn).toggleStyle(.switch).labelsHidden()
        }
    }
}

/// Theme cards in a grid; the selected one gets an accent ring.
struct ThemeGrid: View {
    @Binding var selection: String

    /// A card is a button, and the chosen one is also selected.
    nonisolated static func traits(isSelected: Bool) -> AccessibilityTraits {
        isSelected ? [.isButton, .isSelected] : .isButton
    }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 12)], spacing: 14) {
            ForEach(EditorThemes.all) { theme in
                ThemeCard(theme: theme, isSelected: theme.id == selection)
                    .onTapGesture {
                        withAnimation(Motion.snappy) { selection = theme.id }
                    }
                    .accessibilityAddTraits(Self.traits(isSelected: theme.id == selection))
            }
        }
        .padding(.vertical, 4)
    }
}

struct ThemeCard: View {
    let theme: EditorTheme
    let isSelected: Bool
    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false

    var body: some View {
        let palette = theme.palette(dark: colorScheme == .dark)
        VStack(alignment: .leading, spacing: 6) {
            ThemeSample(palette: palette)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(palette.background.color, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isSelected ? Color.accentColor : Color.primary.opacity(0.12),
                            lineWidth: Self.ringWidth(isSelected: isSelected))
                }
                .scaleEffect(Self.hoverScale(isHovered: isHovered, isSelected: isSelected))
                .shadow(color: .black.opacity(isHovered ? 0.18 : 0.08), radius: isHovered ? 6 : 2, y: 1)
            HStack(spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .transition(.motionPop)
                }
                Text(theme.name)
                    .fontWeight(Self.nameWeight(isSelected: isSelected))
                if theme.isAutomatic {
                    Text(L10n.t("native.settings.editor.automatic"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: Capsule())
                }
            }
            .font(.callout)
        }
        .contentShape(Rectangle())
        .onHover { hovering in withAnimation(Motion.snappy) { isHovered = hovering } }
        .animation(Motion.snappy, value: isSelected)
    }

    /// The picked card's ring is thicker, so the choice reads from the shape too.
    nonisolated static func ringWidth(isSelected: Bool) -> CGFloat { isSelected ? 2.5 : 1 }

    /// An unpicked card lifts a little on hover; the picked one stays put.
    nonisolated static func hoverScale(isHovered: Bool, isSelected: Bool) -> CGFloat {
        isHovered && !isSelected ? 1.02 : 1
    }

    /// The picked card's name is bold.
    nonisolated static func nameWeight(isSelected: Bool) -> Font.Weight {
        isSelected ? .semibold : .regular
    }
}

/// A few lines of a server config, colored like the editor would.
struct ThemeSample: View {
    let palette: EditorTheme.Palette

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            line([("# Paper global config", "comment")])
            line([("chunk-loading", "property"), (":", "punctuation")])
            line([("  max-rate", "property"), (": ", "punctuation"), ("100.0", "number")])
            line([("  enabled", "property"), (": ", "punctuation"), ("true", "boolean")])
            line([("motd", "property"), (": ", "punctuation"), ("\"Hello\"", "string")])
        }
        .font(.system(size: 10.5, design: .monospaced))
        .lineLimit(1)
    }

    private func line(_ parts: [(String, String)]) -> Text {
        parts.reduce(Text("")) { text, part in
            let color = Color(nsColor: Self.tokenColor(palette, token: part.1))
            return text + Text(part.0).foregroundStyle(color)
        }
    }

    /// The color of a token; a token the theme leaves out is drawn in the text color.
    nonisolated static func tokenColor(_ palette: EditorTheme.Palette, token: String) -> NSColor {
        palette.color(forToken: token) ?? palette.foreground.nsColor
    }
}
