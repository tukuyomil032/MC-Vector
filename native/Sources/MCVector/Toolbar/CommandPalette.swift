// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import SwiftUI

/// One row of the ⌘K command palette.
struct CommandPaletteItem: Identifiable {
    let id: String
    let title: String
    let symbol: String
    var tint: Color?
    let group: String
    /// Extra words that also match the query (the English view id, a group name).
    var keywords = ""
    /// Shown beside the row in the larger palette.
    var detail: String?
    var shortcut: String?
    let run: () -> Void
}

/// What React's ⌘K palette offers: jump to a view, run a server action, switch
/// the server.
@MainActor
enum CommandPaletteCatalog {
    static func items(app: AppState, runtime: ServerRuntime) -> [CommandPaletteItem] {
        navigation(app) + serverActions(app, runtime) + servers(app)
    }

    private static func navigation(_ app: AppState) -> [CommandPaletteItem] {
        let navigate = L10n.t("commandPalette.navigate")
        var items = (AppRoute.serverViews + [.proxy]).map { route in
            CommandPaletteItem(
                id: "nav-\(route.rawValue)", title: L10n.t(route.labelKey), symbol: route.symbol,
                group: navigate, keywords: route.rawValue
            ) { app.navigate(to: route) }
        }
        items.append(
            CommandPaletteItem(
                id: "settings", title: L10n.t("nav.settings"), symbol: "gearshape", group: navigate,
                keywords: "settings", shortcut: "⌘,"
            ) { app.openSettings() })
        return items
    }

    /// Same enabling rules as the toolbar: start when stopped or crashed,
    /// stop and restart while online.
    private static func serverActions(_ app: AppState, _ runtime: ServerRuntime) -> [CommandPaletteItem] {
        guard let server = app.selectedServer else { return [] }
        let actions = L10n.t("commandPalette.serverActions")
        let status = runtime.status(of: server.id)
        var items: [CommandPaletteItem] = []
        if ServerStatusStyle.canStart(status) {
            items.append(
                CommandPaletteItem(
                    id: "server-start", title: L10n.t("server.actions.start"), symbol: "play.fill",
                    group: actions, keywords: "start", detail: server.name
                ) { Task { await runtime.start(server.id) } })
        }
        if status == "online" {
            items.append(
                CommandPaletteItem(
                    id: "server-stop", title: L10n.t("server.actions.stop"), symbol: "stop.fill",
                    group: actions, keywords: "stop", detail: server.name
                ) { Task { await runtime.stop(server.id) } })
            items.append(
                CommandPaletteItem(
                    id: "server-restart", title: L10n.t("server.actions.restart"), symbol: "arrow.clockwise",
                    group: actions, keywords: "restart", detail: server.name
                ) { Task { await runtime.restart(server.id) } })
        }
        return items
    }

    private static func servers(_ app: AppState) -> [CommandPaletteItem] {
        var items: [CommandPaletteItem] = []
        let servers = L10n.t("commandPalette.servers")
        items.append(
            CommandPaletteItem(
                id: "add-server", title: L10n.t("nav.addServer"), symbol: "plus", group: servers,
                keywords: "add server"
            ) { app.activeSheet = .addServerChoice })
        for server in app.servers {
            items.append(
                CommandPaletteItem(
                    id: "server-\(server.id)", title: server.name, symbol: "circle.fill",
                    tint: ServerStatusStyle.color(server.status), group: servers,
                    keywords: server.groupName ?? "",
                    detail: "\(server.software) \(server.version)"
                ) { app.selectServer(server.id) })
        }
        return items
    }
}

/// What the palette shows for a query, and where ↑ ↓ move the highlight.
enum CommandPaletteSearch {
    /// Items whose title, keywords or group contain the query (trimmed, any
    /// case); all of them for an empty query.
    static func matches(_ items: [CommandPaletteItem], query: String) -> [CommandPaletteItem] {
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter {
            $0.title.lowercased().contains(needle) || $0.keywords.lowercased().contains(needle)
                || $0.group.lowercased().contains(needle)
        }
    }

    /// The groups in the order their first item appears.
    static func groups(of items: [CommandPaletteItem]) -> [String] {
        items.reduce(into: [String]()) { if !$0.contains($1.group) { $0.append($1.group) } }
    }

    /// The id `step` rows from `current` (the first row when it is not
    /// listed), wrapping at both ends; nil when nothing is listed.
    static func step(from current: String?, in items: [CommandPaletteItem], by step: Int) -> String? {
        guard !items.isEmpty else { return nil }
        let index = items.firstIndex { $0.id == current } ?? 0
        let count = items.count
        return items[((index + step) % count + count) % count].id
    }
}

/// The palette's query field and grouped results, driven by ↑ ↓ ⏎ and Esc.
/// Every palette look (sheet, card, floating bar) puts this inside its own frame.
struct CommandPaletteList: View {
    let items: [CommandPaletteItem]
    /// The larger palette shows the selected row's detail on the right.
    var showsDetail = false
    /// Grows the results only after typing (the floating bar).
    var showsResultsOnlyWhenTyping = false
    let close: () -> Void

    @State private var query = ""
    @State private var highlighted: String?
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            field
            if !showsResultsOnlyWhenTyping || !query.isEmpty {
                Divider()
                HStack(spacing: 0) {
                    results
                    if showsDetail {
                        Divider()
                        detailPane.frame(width: 220)
                    }
                }
            }
        }
        .onAppear { isFieldFocused = true }
        .onChange(of: query) { highlighted = matches.first?.id }
    }

    private var matches: [CommandPaletteItem] { CommandPaletteSearch.matches(items, query: query) }

    private var current: CommandPaletteItem? {
        let list = matches
        return list.first { $0.id == highlighted } ?? list.first
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(L10n.t("commandPalette.placeholder"), text: $query)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isFieldFocused)
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.return) {
                    if let current { run(current) }
                    return .handled
                }
                .onKeyPress(.escape) {
                    close()
                    return .handled
                }
            if !query.isEmpty {
                Button(L10n.t("commandPalette.clearSearch"), systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private var results: some View {
        let list = matches
        let groups = CommandPaletteSearch.groups(of: list)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if list.isEmpty {
                        Text(L10n.t("commandPalette.noResultsFor", ["query": query]))
                            .foregroundStyle(.secondary)
                            .padding(16)
                    }
                    ForEach(groups, id: \.self) { group in
                        Text(group)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 12)
                            .padding(.top, 8)
                            .padding(.bottom, 2)
                        ForEach(list.filter { $0.group == group }) { item in
                            row(item).id(item.id)
                        }
                    }
                }
                .padding(8)
            }
            .onChange(of: highlighted) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ item: CommandPaletteItem) -> some View {
        let isCurrent = item.id == current?.id
        return Button {
            run(item)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .foregroundStyle(item.tint ?? (isCurrent ? Color.white : Color.secondary))
                    .frame(width: 20)
                Text(item.title).lineLimit(1)
                Spacer(minLength: 8)
                if !showsDetail, let detail = item.detail {
                    Text(detail).foregroundStyle(isCurrent ? Color.white.opacity(0.8) : Color.secondary)
                        .lineLimit(1)
                }
                if let shortcut = item.shortcut {
                    Text(shortcut).font(.callout.monospaced())
                        .foregroundStyle(isCurrent ? Color.white.opacity(0.8) : Color.secondary)
                }
            }
            .foregroundStyle(isCurrent ? Color.white : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isCurrent ? Color.accentColor : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { if $0 { highlighted = item.id } }
    }

    private var detailPane: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let current {
                Image(systemName: current.symbol)
                    .font(.system(size: 28))
                    .foregroundStyle(current.tint ?? Color.accentColor)
                Text(current.title).font(.headline)
                Text(current.group).foregroundStyle(.secondary)
                if let detail = current.detail { Text(detail).foregroundStyle(.secondary) }
                Spacer()
                HStack {
                    Text("⏎").font(.callout.monospaced())
                    if let shortcut = current.shortcut {
                        Text(shortcut).font(.callout.monospaced())
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func move(_ step: Int) -> KeyPress.Result {
        if let next = CommandPaletteSearch.step(from: current?.id, in: matches, by: step) { highlighted = next }
        return .handled
    }

    private func run(_ item: CommandPaletteItem) {
        close()
        item.run()
    }
}

/// ⌘K in the main window: the palette as a sheet. The look is still being
/// chosen in the UI Playground (Tauri card, Spotlight bar, Raycast, sheet).
struct CommandPaletteSheet: View {
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        CommandPaletteList(items: CommandPaletteCatalog.items(app: app, runtime: runtime)) { dismiss() }
            .frame(width: 520, height: 420)
    }
}
