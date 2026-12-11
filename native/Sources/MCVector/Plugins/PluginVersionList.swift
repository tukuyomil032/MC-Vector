// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// One installable version of a plugin, as the version list shows it.
struct PluginVersionChoice: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// Minecraft versions the version says it supports.
    let gameVersions: [String]
    /// Server software it is built for (paper, spigot, bukkit…).
    let loaders: [String]
    let published: Date?
    /// It supports this server's Minecraft version and software.
    let isCompatible: Bool
}

extension PluginVersionChoice {
    /// A version as the Plugins screen lists it, judged against the server.
    init(record: PluginVersionRecord, serverVersion: String, serverSoftware: String) {
        self.init(
            id: record.id, name: record.name, gameVersions: record.gameVersions, loaders: record.loaders,
            published: record.published.flatMap(PluginInspector.parseDate),
            serverVersion: serverVersion, serverSoftware: serverSoftware)
    }

    /// Builds a choice and decides whether it fits the server.
    init(
        id: String, name: String, gameVersions: [String], loaders: [String], published: Date?,
        serverVersion: String, serverSoftware: String
    ) {
        self.init(
            id: id, name: name, gameVersions: gameVersions, loaders: loaders, published: published,
            isCompatible: Self.supports(gameVersions, serverVersion: serverVersion)
                && Self.runs(on: serverSoftware, loaders: loaders))
    }

    /// The Minecraft version is listed, or covered by an "1.21.x" entry. An empty list says nothing,
    /// so it counts as supported.
    nonisolated static func supports(_ gameVersions: [String], serverVersion: String) -> Bool {
        guard !gameVersions.isEmpty else { return true }
        return gameVersions.contains { entry in
            if entry == serverVersion { return true }
            guard entry.hasSuffix(".x") else { return false }
            let prefix = String(entry.dropLast(2))
            return serverVersion == prefix || serverVersion.hasPrefix(prefix + ".")
        }
    }

    /// Software that can load plugins built for each loader name (Paper runs Spigot and Bukkit
    /// plugins, Purpur runs Paper's, and so on). No loaders listed counts as supported.
    nonisolated static func runs(on software: String, loaders: [String]) -> Bool {
        guard !loaders.isEmpty else { return true }
        let accepted: Set<String> =
            switch software.lowercased() {
            case "purpur": ["purpur", "paper", "spigot", "bukkit"]
            case "paper": ["paper", "spigot", "bukkit"]
            case "folia": ["folia"]
            case "spigot": ["spigot", "bukkit"]
            case "bukkit", "craftbukkit": ["bukkit"]
            case "velocity": ["velocity"]
            case "waterfall": ["waterfall", "bungeecord"]
            case "bungeecord": ["bungeecord"]
            default: [software.lowercased()]
            }
        return loaders.contains { accepted.contains($0.lowercased()) }
    }

    /// The Minecraft versions in short: up to three listed, more as "oldest–newest".
    nonisolated static func rangeText(_ gameVersions: [String]) -> String {
        let sorted = gameVersions.sorted { compare($0, $1) }
        guard sorted.count > 3, let first = sorted.first, let last = sorted.last else {
            return sorted.joined(separator: ", ")
        }
        return "\(first)–\(last)"
    }

    /// Numeric order of dotted versions ("1.9" before "1.10"); other text sorts after numbers.
    nonisolated static func compare(_ lhs: String, _ rhs: String) -> Bool {
        let left = lhs.split(separator: ".").map { Int($0) }
        let right = rhs.split(separator: ".").map { Int($0) }
        for index in 0..<max(left.count, right.count) {
            let leftPart = index < left.count ? left[index] : 0
            let rightPart = index < right.count ? right[index] : 0
            if leftPart == rightPart { continue }
            switch (leftPart, rightPart) {
            case (let leftValue?, let rightValue?): return leftValue < rightValue
            case (nil, _): return false
            case (_, nil): return true
            }
        }
        return lhs < rhs
    }

    /// The version picked first: the one asked for when it is in the list, otherwise the newest
    /// that fits the server, otherwise the newest. Lists come newest first.
    nonisolated static func defaultSelection(in choices: [PluginVersionChoice], preferred: String?) -> String? {
        if let preferred, choices.contains(where: { $0.id == preferred }) { return preferred }
        return (choices.first(where: \.isCompatible) ?? choices.first)?.id
    }
}

/// The versions of a plugin with the Minecraft versions and software each supports; the user
/// picks one. Used by the Plugins inspector and by the assistant's install approval card.
struct PluginVersionList: View {
    let choices: [PluginVersionChoice]
    @Binding var selection: String?
    /// Rows to show before the list scrolls (the approval card keeps it short).
    var maxVisibleRows: Int? = nil

    private static let rowHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(choices) { choice in
                        PluginVersionRow(choice: choice, isSelected: choice.id == selection)
                            .contentShape(Rectangle())
                            .onTapGesture { withAnimation(Motion.snappy) { selection = choice.id } }
                            .accessibilityAddTraits(choice.id == selection ? [.isButton, .isSelected] : .isButton)
                    }
                }
            }
            .frame(maxHeight: maxVisibleRows.map { CGFloat($0) * Self.rowHeight })
            if let picked = choices.first(where: { $0.id == selection }), !picked.isCompatible {
                Label(L10n.t("native.plugins.versions.incompatibleNote"), systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .transition(.opacity)
            }
        }
    }
}

private struct PluginVersionRow: View {
    let choice: PluginVersionChoice
    let isSelected: Bool
    @State private var showsAllVersions = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                .contentTransition(.symbolEffect(.replace))
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: choice.name).font(.body.weight(.medium)).lineLimit(1)
                    if choice.isCompatible {
                        Label(L10n.t("native.plugins.versions.compatible"), systemImage: "checkmark.seal.fill")
                            .labelStyle(.iconOnly)
                            .foregroundStyle(.green)
                            .help(L10n.t("native.plugins.versions.compatible"))
                    }
                    Spacer(minLength: 8)
                    if let published = choice.published {
                        Text(published, format: .dateTime.year().month().day())
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 6) {
                    if !choice.gameVersions.isEmpty {
                        Button {
                            showsAllVersions = true
                        } label: {
                            Label(PluginVersionChoice.rangeText(choice.gameVersions), systemImage: "cube")
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("native.plugins.versions.showAll"))
                        .popover(isPresented: $showsAllVersions) {
                            Text(
                                verbatim: choice.gameVersions.sorted { PluginVersionChoice.compare($1, $0) }
                                    .joined(separator: ", ")
                            )
                            .font(.callout)
                            .frame(width: 260, alignment: .leading)
                            .padding(12)
                        }
                    }
                    if !choice.loaders.isEmpty {
                        Text(verbatim: choice.loaders.joined(separator: " · "))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? AnyShapeStyle(.tint.opacity(0.12)) : AnyShapeStyle(.clear)))
    }
}
