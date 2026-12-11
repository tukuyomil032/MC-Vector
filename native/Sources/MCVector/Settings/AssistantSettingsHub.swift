// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import GlassKit
import SwiftUI

/// Settings › AI Assistant: what the assistant's settings cover (the assistant in the app,
/// and the MCP tools an AI uses), then one glass card per page to open: General, Models,
/// Permissions.
struct AssistantSettingsHub: View {
    /// Opens one of the assistant's pages (it joins the window's back and forward history).
    let open: (AppPane) -> Void

    @Environment(AssistantPresentation.self) private var assistant
    @Environment(\.glassAppearance) private var appearance

    struct Entry: Identifiable {
        let pane: AppPane
        let symbol: String
        let tint: Color
        let titleKey: String
        let detailKey: String
        var id: AppPane { pane }
    }

    static let entries: [Entry] = [
        Entry(
            pane: .assistantGeneral, symbol: "gearshape.fill", tint: .gray,
            titleKey: "native.settings.assistantHub.general", detailKey: "native.settings.assistantHub.general.detail"),
        Entry(
            pane: .assistantModels, symbol: "slider.horizontal.3", tint: .purple,
            titleKey: "native.settings.assistantHub.models", detailKey: "native.settings.assistantHub.models.detail"),
        Entry(
            pane: .assistantTools, symbol: "checkmark.shield.fill", tint: .orange,
            titleKey: "native.settings.assistantHub.tools", detailKey: "native.settings.assistantHub.tools.detail"),
    ]

    static let cardCorner: CGFloat = 18
    static let markCorner: CGFloat = 24

    var body: some View {
        ScrollView {
            VStack(spacing: 30) {
                header
                cards
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 32)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Group {
                if #available(macOS 26, *) {
                    AssistantMark(style: assistant.settings.markStyle, size: 56)
                } else {
                    Image(systemName: "sparkles").font(.system(size: 40))
                }
            }
            .frame(width: 96, height: 96)
            .modifier(HubGlass(corner: Self.markCorner, interactive: false, usesGlass: appearance.usesLiquidGlass))
            Text(L10n.t("native.settings.assistant"))
                .font(.largeTitle.weight(.bold))
            Text(L10n.t("native.settings.assistantHub.subtitle"))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var cards: some View {
        let list = VStack(spacing: 12) {
            ForEach(Self.entries) { entry in
                card(entry)
            }
        }
        if #available(macOS 26, *), appearance.usesLiquidGlass {
            GlassEffectContainer(spacing: 12) { list }
        } else {
            list
        }
    }

    private func card(_ entry: Entry) -> some View {
        Button {
            open(entry.pane)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: entry.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(
                        LinearGradient(
                            colors: [entry.tint.opacity(0.95), entry.tint.opacity(0.65)], startPoint: .top,
                            endPoint: .bottom),
                        in: .rect(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.t(entry.titleKey)).font(.headline)
                    Text(L10n.t(entry.detailKey))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: Self.cardCorner))
            .modifier(HubGlass(corner: Self.cardCorner, interactive: true, usesGlass: appearance.usesLiquidGlass))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L10n.t(entry.detailKey))
    }
}

/// Liquid Glass behind the hub's mark and cards (pressable on the cards); a plain fill where
/// Liquid Glass is not drawn (macOS 15, or the forced fallback).
private struct HubGlass: ViewModifier {
    let corner: CGFloat
    let interactive: Bool
    let usesGlass: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        if #available(macOS 26, *), usesGlass {
            content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay { shape.strokeBorder(.white.opacity(0.08), lineWidth: 1) }
        }
    }
}
