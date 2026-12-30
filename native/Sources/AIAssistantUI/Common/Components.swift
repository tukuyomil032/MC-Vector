import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module for macOS 15 and later; Load provider PNGs from the module bundle; removed unused workspace and terminal helpers; the Apple Intelligence symbol for the on-device provider; the provider icon is public. Not the original Droppy Code.
import AppKit
import SwiftUI

public struct ProviderIcon: View {
    let provider: ProviderKind
    let size: CGFloat

    public init(provider: ProviderKind, size: CGFloat = 14) {
        self.provider = provider
        self.size = size
    }

    public var body: some View {
        icon
            .frame(width: size, height: size)
    }

    @ViewBuilder
    private var icon: some View {
        if provider == .appleIntelligence {
            // The system's Apple Intelligence symbol in the assistant mark's colours.
            Image(systemName: AssistantMark.symbolName)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(AssistantMark.sweep)
        } else if let image = ProviderIconAssets.image(for: provider) {
            Image(nsImage: image)
                .resizable()
                .renderingMode(provider == .codex ? .template : .original)
                .foregroundStyle(Chrome.primaryText)
                .aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "sparkles")
                .resizable()
                .aspectRatio(contentMode: .fit)
                .foregroundStyle(Chrome.primaryText)
        }
    }
}

@MainActor
private enum ProviderIconAssets {
    private static let images: [String: NSImage] = Dictionary(
        uniqueKeysWithValues: ProviderKind.allCases.compactMap { provider in
            guard let url = AssistantResources.bundle.url(forResource: provider.iconName, withExtension: "png"),
                let image = NSImage(contentsOf: url)
            else { return nil }
            return (provider.iconName, image)
        })

    static func image(for provider: ProviderKind) -> NSImage? {
        images[provider.iconName]
    }
}

enum RelativeTime {
    /// Dates older than a week by their formatted day: every sidebar row past that age
    /// asked ICU again on each evaluation of the list.
    @MainActor private static var days = RecentCache<Date, String>(limit: 256)

    @MainActor
    static func short(_ date: Date, now: Date = .now) -> String {
        let seconds = now.timeIntervalSince(date)
        switch seconds {
        case ..<60: return t("native.assistant.common.relativeTime.now", "now")
        case ..<3_600:
            return t("native.assistant.common.relativeTime.minutes", "{count}m", ["count": String(Int(seconds / 60))])
        case ..<86_400:
            return t("native.assistant.common.relativeTime.hours", "{count}h", ["count": String(Int(seconds / 3_600))])
        case ..<604_800:
            return t("native.assistant.common.relativeTime.days", "{count}d", ["count": String(Int(seconds / 86_400))])
        default:
            if let day = days.value(for: date) { return day }
            let day = date.formatted(.dateTime.month(.abbreviated).day().locale(AssistantStrings.locale()))
            days.insert(day, for: date)
            return day
        }
    }

    @MainActor
    static func duration(_ interval: TimeInterval) -> String {
        Duration.seconds(max(0, Int(interval.rounded())))
            .formatted(
                .units(
                    allowed: [.seconds, .minutes, .hours], width: .narrow, maximumUnitCount: 2,
                    fractionalPart: .hide(rounded: .down)
                ).locale(AssistantStrings.locale()))
    }
}

struct DiffStatLabel: View {
    let additions: Int
    let deletions: Int

    var body: some View {
        HStack(spacing: 4) {
            Text("+\(additions)").foregroundStyle(Chrome.success)
            Text("−\(deletions)").foregroundStyle(Chrome.danger)
        }
        .font(.caption.monospacedDigit())
    }
}

/// A compact, borderless control used inside glass surfaces, where nested glass would muddy the material.
struct ChipButtonStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration, isActive: isActive)
    }

    private struct ChipBody: View {
        let configuration: Configuration
        let isActive: Bool
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.callout)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .background {
                    Capsule().fill(fill)
                }
                .contentShape(.capsule)
                .onHover { isHovering = $0 }
                .animation(.easeOut(duration: 0.12), value: isHovering)
        }

        private var fill: AnyShapeStyle {
            if isActive { return AnyShapeStyle(.tint.opacity(configuration.isPressed ? 0.26 : 0.16)) }
            if configuration.isPressed { return AnyShapeStyle(.primary.opacity(0.12)) }
            return AnyShapeStyle(.primary.opacity(isHovering ? 0.07 : 0))
        }
    }
}

extension ButtonStyle where Self == ChipButtonStyle {
    static var chip: ChipButtonStyle { ChipButtonStyle() }

    static func chip(active: Bool) -> ChipButtonStyle {
        ChipButtonStyle(isActive: active)
    }
}
