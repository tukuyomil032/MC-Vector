// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// Standard source-list sidebar with the same contents as the React sidebar:
/// the per-server views, Proxy Network, then the servers (grouped by
/// `groupName`) and Add Server.
///
/// The list selection is the view. Server rows switch the active server and show
/// it with a checkmark, so the selected view stays highlighted.
struct SidebarView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        // The standard source-list rows (32 pt apart, like BrewBrowser); only
        // the icons are a size larger, as in BrewBrowser.
        List(
            selection: Binding(
                get: { app.route },
                set: { if let route = $0 { app.navigate(to: route) } }
            )
        ) {
            Section {
                ForEach(AppRoute.serverViews, id: \.self) { route in
                    NavLabel(route: route).tag(route)
                }
            }
            Section {
                NavLabel(route: .proxy).tag(AppRoute.proxy)
            }
        }
        .listStyle(.sidebar)
        // React keeps the servers in their own panel at the bottom, with Add
        // Server pinned to the bottom-left corner.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ServerPanel(groups: serverGroups)
        }
    }

    private var serverGroups: [(title: String, servers: [ServerProfile])] {
        Self.serverGroups(app.servers)
    }

    /// Named groups in first-seen order, then servers without a group. With no
    /// named group at all, everything sits under "Servers" (React server panel).
    static func serverGroups(_ servers: [ServerProfile]) -> [(title: String, servers: [ServerProfile])] {
        var order: [String] = []
        var byGroup: [String: [ServerProfile]] = [:]
        var ungrouped: [ServerProfile] = []
        for server in servers {
            guard let group = server.groupName?.trimmingCharacters(in: .whitespaces), !group.isEmpty else {
                ungrouped.append(server)
                continue
            }
            if byGroup[group] == nil { order.append(group) }
            byGroup[group, default: []].append(server)
        }
        var result = order.map { (title: $0, servers: byGroup[$0] ?? []) }
        if !ungrouped.isEmpty {
            let title = order.isEmpty ? L10n.t("nav.servers") : L10n.t("server.list.ungrouped")
            result.append((title: title, servers: ungrouped))
        }
        return result
    }
}

/// A view item: its name at the standard size and its icon one size larger.
private struct NavLabel: View {
    let route: AppRoute

    var body: some View {
        Label {
            Text(L10n.t(route.labelKey))
        } icon: {
            Image(systemName: route.symbol).imageScale(.large)
        }
    }
}

/// The servers by group, then Add Server, under the views (React server panel).
/// It hugs its rows and scrolls once they pass `maxListHeight`.
private struct ServerPanel: View {
    let groups: [(title: String, servers: [ServerProfile])]
    @Environment(AppState.self) private var app
    @Environment(OnboardingCoordinator.self) private var onboarding
    /// The rows' own height, so the panel hugs them until it scrolls.
    @State private var rowsHeight: CGFloat = 0

    static let maxListHeight: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.horizontal, 6)
            ScrollView {
                rows.onGeometryChange(for: CGFloat.self, of: \.size.height) { rowsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(rowsHeight, Self.maxListHeight))
            Button {
                app.activeSheet = .addServerChoice
            } label: {
                Label(L10n.t("nav.addServer"), systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .glassButtonStyle()
            .controlSize(.large)
            .background { GuideAnchor(name: .addServer, targets: onboarding.guide.targets) }
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
        .animation(Motion.standard, value: groups.flatMap(\.servers).map(\.id))
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(groups, id: \.title) { group in
                Text(group.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                ForEach(group.servers, id: \.id) { server in
                    ServerRow(server: server, isActive: server.id == app.selectedServerID)
                        .padding(.horizontal, 10)
                        .transition(.motionFade)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One server: status dot, name, software and version. Clicking makes it the
/// active server; the context menu holds the React server actions.
private struct ServerRow: View {
    let server: ServerProfile
    let isActive: Bool
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @State private var isHovered = false

    var body: some View {
        Button {
            app.selectServer(server.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "circle.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(ServerStatusStyle.color(runtime.status(of: server.id)))
                    .animation(Motion.standard, value: runtime.status(of: server.id))
                    .symbolEffect(
                        .pulse,
                        isActive: ["starting", "stopping", "restarting"].contains(runtime.status(of: server.id))
                    )
                    .frame(width: 16)
                    .accessibilityLabel(Text(L10n.t(ServerStatusStyle.labelKey(runtime.status(of: server.id)))))
                VStack(alignment: .leading, spacing: 1) {
                    Text(server.name)
                        .fontWeight(isActive ? .semibold : .regular)
                        .lineLimit(1)
                    Text("\(server.software) \(server.version)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if isActive {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tint)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(isActive ? 0.09 : (isHovered ? 0.05 : 0)))
            }
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in withAnimation(Motion.snappy) { isHovered = hovering } }
        .animation(Motion.snappy, value: isActive)
        .help(L10n.t("nav.selectServer", ["name": server.name]))
        .contextMenu { ServerContextMenu(server: server) }
    }
}

/// The React server context menu: clone, save as template, delete.
private struct ServerContextMenu: View {
    let server: ServerProfile
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback

    var body: some View {
        let actions = ServerActions(app: app, feedback: feedback)
        Button(L10n.t("native.serverSettings.menu"), systemImage: "gearshape") {
            app.openServerSettings(serverID: server.id)
        }
        Divider()
        Button(L10n.t("server.actions.clone"), systemImage: "doc.on.doc") {
            Task { await actions.clone(server) }
        }
        Button(L10n.t("server.actions.saveTemplate"), systemImage: "rectangle.stack") {
            Task { await actions.saveAsTemplate(server) }
        }
        Divider()
        Button(L10n.t("common.delete"), systemImage: "trash", role: .destructive) {
            Task { await actions.delete(server) }
        }
    }
}
