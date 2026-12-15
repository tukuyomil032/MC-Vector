// SPDX-License-Identifier: AGPL-3.0-only
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; localized preview labels;
// change lists, file lists, version changes and a plugin version picker the host can supply.
// Part of a modified version of Droppy Code (see NOTICE.md).
//
// What an approval card shows for an MC-Vector server tool: the file diff, the plugin
// and where it comes from and goes, or the players a restart would drop; localized UI labels.

import AIAssistantCore
import SwiftUI

/// Draws the list a user picks a plugin version from on an install card. The host app supplies
/// its own (the same list as its Plugins screen); without one the card shows a plain list.
public typealias PluginVersionPickerBuilder =
    @MainActor (_ versions: [PreviewPluginVersion], _ selection: Binding<String?>) -> AnyView

extension EnvironmentValues {
    @Entry public var assistantPluginVersionPicker: PluginVersionPickerBuilder? = nil
}

/// The body of an approval card for one `ApprovalPreview`.
@available(macOS 26, *)
struct ApprovalPreviewView: View {
    let preview: ApprovalPreview
    let detail: ApprovalDetail
    let requestID: String
    /// The plugin version picked on an install card.
    var versionSelection: Binding<String?> = .constant(nil)

    var body: some View {
        switch preview {
        case .fileChange(let change):
            FileChangePreviewView(change: change, requestID: requestID)
        case .plugin(let plugin):
            PluginPreviewView(plugin: plugin, detail: detail, versionSelection: versionSelection)
        case .serverControl(let control):
            ServerControlPreviewView(control: control)
        case .serverCreation(let creation):
            ServerCreationPreviewView(creation: creation)
        case .command(let command):
            CommandPreviewView(command: command)
        case .commandPreview(let command):
            CommandPreviewView(command: command.command)
        case .changes(let changes):
            ChangesPreviewView(changes: changes)
        case .files(let files):
            FilesPreviewView(files: files)
        case .versionChange(let change):
            VersionChangePreviewView(change: change)
        }
    }
}

// MARK: - Command

@available(macOS 26, *)
private struct CommandPreviewView: View {
    let command: String

    var body: some View {
        Text(command)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
            .lineLimit(6)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Changes (settings, player lists, renames, clones)

@available(macOS 26, *)
private struct ChangesPreviewView: View {
    let changes: PreviewChanges

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(changes.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: row.label)
                        .font(.caption)
                        .foregroundStyle(Chrome.secondaryText)
                        .frame(minWidth: 64, alignment: .leading)
                    if let before = row.before {
                        Text(verbatim: before)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Chrome.secondaryText)
                            .strikethrough(row.after != nil, color: Chrome.secondaryText.opacity(0.6))
                            .lineLimit(2)
                    }
                    if row.before != nil, row.after != nil {
                        Image(systemName: "arrow.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Chrome.secondaryText)
                    }
                    if let after = row.after {
                        Text(verbatim: after)
                            .font(.callout.monospacedDigit().weight(.medium))
                            .lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
                .textSelection(.enabled)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Files

@available(macOS 26, *)
private struct FilesPreviewView: View {
    let files: PreviewFiles
    @State private var showsAll = false

    private static let collapsedCount = 6

    var body: some View {
        let shown = showsAll ? files.entries : Array(files.entries.prefix(Self.collapsedCount))
        VStack(alignment: .leading, spacing: 4) {
            ForEach(shown, id: \.path) { entry in
                HStack(spacing: 6) {
                    Image(systemName: entry.isDirectory ? "folder" : "doc")
                        .foregroundStyle(Chrome.secondaryText)
                        .frame(width: 16)
                    Text(verbatim: entry.path)
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    if let bytes = entry.bytes {
                        Text(Int64(bytes), format: .byteCount(style: .file))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Chrome.secondaryText)
                    }
                }
            }
            if files.entries.count > Self.collapsedCount {
                Button {
                    withAnimation(.snappy(duration: 0.25)) { showsAll.toggle() }
                } label: {
                    Text(
                        verbatim: showsAll
                            ? t("native.assistant.approval.files.showFewer", "Show fewer")
                            : t(
                                "native.assistant.approval.files.showAll", "Show all {count}",
                                ["count": String(files.entries.count)])
                    )
                    .font(.caption)
                }
                .buttonStyle(.link)
            }
            Divider().padding(.vertical, 2)
            HStack {
                Text(
                    verbatim: t(
                        "native.assistant.approval.files.total", "{count} items", ["count": String(files.entries.count)]
                    ))
                Spacer()
                Text(Int64(files.totalBytes), format: .byteCount(style: .file))
                    .monospacedDigit()
            }
            .font(.caption)
            .foregroundStyle(Chrome.secondaryText)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Version change (server jar upgrade)

@available(macOS 26, *)
private struct VersionChangePreviewView: View {
    let change: PreviewVersionChange

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                versionBox(change.softwareBefore, change.versionBefore, emphasized: false)
                Image(systemName: "arrow.right")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Chrome.secondaryText)
                versionBox(change.softwareAfter, change.versionAfter, emphasized: true)
                Spacer(minLength: 0)
            }
            if let java = change.requiredJava, !java.isEmpty {
                PreviewRow(label: t("native.assistant.approval.version.java", "Java")) {
                    Text(verbatim: java).font(.callout.monospacedDigit())
                }
            }
            ForEach(change.warnings, id: \.self) { warning in
                Label {
                    Text(verbatim: warning).font(.callout)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Chrome.warning)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func versionBox(_ software: String, _ version: String, emphasized: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: software).font(.caption).foregroundStyle(Chrome.secondaryText)
            Text(verbatim: version)
                .font(.title3.monospacedDigit().weight(emphasized ? .semibold : .regular))
                .foregroundStyle(emphasized ? Chrome.primaryText : Chrome.secondaryText)
        }
    }
}

// MARK: - File change

@available(macOS 26, *)
private struct FileChangePreviewView: View {
    let change: PreviewFileChange
    let requestID: String
    /// Open: the diff is what the user is approving.
    @State private var isCollapsed = false

    var body: some View {
        ProposedChangeCard(
            change: ProposedChange(
                id: requestID + ":" + change.path, requestID: requestID, path: change.path,
                before: change.before, after: change.after, summary: change.summary),
            isCollapsed: isCollapsed,
            contextLines: 3
        ) {
            withAnimation(.snappy(duration: 0.25)) { isCollapsed.toggle() }
        }
    }
}

// MARK: - Plugin

@available(macOS 26, *)
private struct PluginPreviewView: View {
    let plugin: PreviewPlugin
    let detail: ApprovalDetail
    var versionSelection: Binding<String?>
    @Environment(\.assistantPluginVersionPicker) private var versionPicker

    private var isDetailed: Bool { detail == .detailed }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                // The plugin's own icon from its listing, in both forms: it is the quickest way
                // to tell which plugin this is.
                PluginIcon(url: plugin.iconURL.isEmpty ? nil : URL(string: plugin.iconURL))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(plugin.name)
                            .font(.callout.weight(.semibold))
                        Text(plugin.version)
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(Chrome.secondaryText)
                    }
                    if isDetailed, plugin.downloads > 0 {
                        // The number in the sentence's language ("974K downloads", not "97万 downloads").
                        Text(
                            verbatim: t(
                                "native.assistant.approval.plugin.downloads",
                                "{count} downloads",
                                [
                                    "count": plugin.downloads.formatted(
                                        .number.notation(.compactName).locale(Locale(identifier: "en")))
                                ]
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(Chrome.secondaryText)
                    }
                }
                Spacer(minLength: 8)
                SourceBadge(source: plugin.source)
            }

            if isDetailed, !plugin.description.isEmpty {
                Text(plugin.description)
                    .font(.callout)
                    .foregroundStyle(Chrome.secondaryText)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                PreviewRow(label: t("native.assistant.approval.plugin.from", "From")) {
                    if let url = URL(string: plugin.projectURL.isEmpty ? plugin.downloadURL : plugin.projectURL) {
                        Link(url.host() ?? plugin.downloadURL, destination: url)
                            .font(.callout)
                    } else {
                        Text(plugin.downloadURL).font(.callout)
                    }
                }
                PreviewRow(
                    label: plugin.action == "remove"
                        ? t("native.assistant.approval.plugin.removes", "Removes")
                        : t("native.assistant.approval.plugin.savesTo", "Saves to")
                ) {
                    Text(plugin.destination)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if !plugin.gameVersions.isEmpty {
                    PreviewRow(label: t("native.assistant.approval.plugin.gameVersion", "Minecraft")) {
                        Text(Self.versionRange(plugin.gameVersions))
                            .font(.callout.monospacedDigit())
                    }
                }
                if isDetailed, !plugin.dependencies.isEmpty {
                    PreviewRow(label: t("native.assistant.approval.plugin.needs", "Needs")) {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(plugin.dependencies, id: \.name) { dependency in
                                HStack(spacing: 4) {
                                    Text(dependency.name).font(.callout)
                                    Text(
                                        verbatim: dependency.required
                                            ? t("native.assistant.approval.plugin.required", "required")
                                            : t("native.assistant.approval.plugin.optional", "optional")
                                    )
                                    .font(.caption)
                                    .foregroundStyle(dependency.required ? Chrome.warning : Chrome.secondaryText)
                                }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))

            if plugin.action != "remove", plugin.versions.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: t("native.assistant.approval.plugin.chooseVersion", "Version to install"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Chrome.secondaryText)
                    if let versionPicker {
                        versionPicker(plugin.versions, versionSelection)
                    } else {
                        Picker(selection: versionSelection) {
                            ForEach(plugin.versions, id: \.id) { version in
                                Text(verbatim: "\(version.name) · \(Self.versionRange(version.gameVersions))")
                                    .tag(Optional(version.id))
                            }
                        } label: {
                            EmptyView()
                        }
                        .labelsHidden()
                    }
                }
            }
        }
    }

    static func versionRange(_ versions: [String]) -> String { GameVersionText.range(versions) }
}

/// Minecraft versions in short for the plugin card.
enum GameVersionText {
    /// "1.21 – 1.21.4" from the oldest to the newest, whatever order the source lists them in;
    /// the single one otherwise.
    static func range(_ versions: [String]) -> String {
        let sorted = versions.sorted(by: isOlder)
        guard let first = sorted.first, let last = sorted.last, first != last else { return sorted.first ?? "" }
        return "\(first) – \(last)"
    }

    /// Numeric order of dotted versions ("1.9" before "1.10"); other text sorts after numbers.
    /// The same order as the Plugins screen's version list.
    static func isOlder(_ lhs: String, _ rhs: String) -> Bool {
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
}

@available(macOS 26, *)
private struct PluginIcon: View {
    let url: URL?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image {
                        image.resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    } else {
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Chrome.overlay(0.12), lineWidth: 1) }
    }

    private var placeholder: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            Image(systemName: "puzzlepiece.extension")
                .foregroundStyle(Chrome.secondaryText)
        }
    }
}

/// Where a plugin is published, in that site's colour.
@available(macOS 26, *)
private struct SourceBadge: View {
    let source: String

    var body: some View {
        Text(verbatim: title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.16), in: .capsule)
    }

    private var title: String {
        switch source.lowercased() {
        case "modrinth": "Modrinth"
        case "hangar": "Hangar"
        case "spigotmc", "spigot", "spiget": "SpigotMC"
        default: source
        }
    }

    private var color: Color {
        switch source.lowercased() {
        case "modrinth": Color(red: 0.11, green: 0.73, blue: 0.40)
        case "hangar": Color(red: 0.25, green: 0.55, blue: 1.0)
        case "spigotmc", "spigot", "spiget": Color(red: 0.96, green: 0.56, blue: 0.18)
        default: Chrome.secondaryText
        }
    }
}

// MARK: - Server control

@available(macOS 26, *)
private struct ServerControlPreviewView: View {
    let control: PreviewServerControl

    var body: some View {
        let players = control.onlinePlayers
        let disconnects = control.action != "start" && players > 0
        HStack(spacing: 8) {
            Image(systemName: disconnects ? "person.2.slash" : "person.2")
                .foregroundStyle(disconnects ? Chrome.warning : Chrome.secondaryText)
            Text(verbatim: message(players: players, disconnects: disconnects))
                .font(.callout)
                .foregroundStyle(disconnects ? Chrome.primaryText : Chrome.secondaryText)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (disconnects ? Chrome.warning.opacity(0.12) : Color.clear),
            in: .rect(cornerRadius: 10, style: .continuous)
        )
    }

    @MainActor private func message(players: Int, disconnects: Bool) -> String {
        if disconnects {
            return players == 1
                ? t(
                    "native.assistant.approval.serverControl.playerDisconnect.one",
                    "1 player is online and will be disconnected.")
                : t(
                    "native.assistant.approval.serverControl.playerDisconnect.other",
                    "{count} players are online and will be disconnected.", ["count": String(players)])
        }
        return control.action == "start"
            ? t(
                "native.assistant.approval.serverControl.startCurrentSettings",
                "The server will start with its current settings.")
            : t("native.assistant.approval.serverControl.noOnlinePlayers", "No players are online.")
    }
}

// MARK: - Server creation

@available(macOS 26, *)
private struct ServerCreationPreviewView: View {
    let creation: PreviewServerCreation

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PreviewRow(label: t("native.assistant.approval.creation.name", "Name")) {
                Text(creation.name).font(.callout.weight(.semibold))
            }
            PreviewRow(label: t("native.assistant.approval.creation.software", "Software")) {
                Text("\(creation.software) \(creation.version)").font(.callout)
            }
            PreviewRow(label: t("native.assistant.approval.creation.memory", "Memory")) {
                Text(
                    verbatim: t(
                        "native.assistant.approval.creation.memoryValue", "{megabytes} MB",
                        ["megabytes": String(creation.memoryMB)])
                )
                .font(.callout.monospacedDigit())
            }
            PreviewRow(label: t("native.assistant.approval.creation.port", "Port")) {
                Text(String(creation.port)).font(.callout.monospacedDigit())
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.3), in: .rect(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Shared

/// A label column and a value, for the plugin facts.
@available(macOS 26, *)
private struct PreviewRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(verbatim: label)
                .font(.caption)
                .foregroundStyle(Chrome.secondaryText)
                .frame(width: 64, alignment: .leading)
            value
            Spacer(minLength: 0)
        }
    }
}
