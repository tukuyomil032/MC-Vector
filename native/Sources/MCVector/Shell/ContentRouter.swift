// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// Content card router (React `AppContentRouter`):
/// 1. app-wide ("static") routes render regardless of the selected server;
/// 2. without a selected server: one centered line + Add Server (CONTENT-noserver-*);
/// 3. otherwise the per-server view.
/// Views not ported yet show `NotPortedView` and are replaced phase by phase.
struct ContentRouter: View {
    @Environment(AppState.self) private var app
    @Environment(AssistantPresentation.self) private var assistant

    /// What the content area shows.
    enum Screen: Equatable {
        /// An app-wide view: Proxy Network and the setup guides.
        case appWide(AppRoute)
        case failed(CoreError)
        case loading
        case server(String)
        /// No server selected; `hasServers` is false when there is none at all.
        case noServer(hasServers: Bool)
    }

    /// Static routes first, then the load state, then the selected server.
    static func screen(route: AppRoute, load: AppState.ServersLoad, selected: String?, hasServers: Bool) -> Screen {
        switch route {
        case .proxy, .proxyHelp, .ngrokGuide: return .appWide(route)
        default: break
        }
        switch load {
        case .failed(let error): return .failed(error)
        case .loading: return .loading
        case .loaded: return selected.map(Screen.server) ?? .noServer(hasServers: hasServers)
        }
    }

    /// One identity per screen, so switching views or servers cross-fades.
    static func contentKey(load: AppState.ServersLoad, selected: String?, route: AppRoute) -> String {
        let state: String =
            switch load {
            case .loading: "loading"
            case .loaded: "loaded"
            case .failed: "failed"
            }
        return "\(state)-\(selected ?? "none")-\(route.rawValue)"
    }

    var body: some View {
        ZStack {
            Group {
                switch Self.screen(
                    route: app.route, load: app.serversLoad, selected: app.selectedServer?.id,
                    hasServers: !app.servers.isEmpty)
                {
                case .appWide(let route): appWideView(route)
                case .failed(let error): ContentStateView(title: error.uiText)
                case .loading:
                    ProgressView(L10n.t("common.loadingView"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                case .server(let serverID): serverView(serverID: serverID)
                case .noServer: noServerState
                }
            }
            // One identity per screen, so switching views or servers cross-fades
            // the old content out while the new one rises in.
            .id(contentKey)
            // Screens built on a Table only fade: rising and scaling resizes the
            // NSTableView every frame and it re-enters its own row measuring.
            .transition(app.route.hostsTable ? .motionFade : .motionRise)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // No cross-fade while the assistant is open: with the old and new screens on screen
        // together next to the panel, the window's layout never settled (AppKit stopped the
        // app with "more Update Constraints in Window passes than there are views"). Not only
        // while the panel shows: right after a switch to the window, it is still closing.
        .animation(assistant.isOpen ? nil : Motion.standard, value: contentKey)
    }

    private var contentKey: String {
        Self.contentKey(load: app.serversLoad, selected: app.selectedServerID, route: app.route)
    }

    @ViewBuilder
    private func appWideView(_ route: AppRoute) -> some View {
        switch route {
        case .proxy: ProxyView()
        case .proxyHelp: ProxyHelpView()
        case .ngrokGuide: NgrokGuideView()
        default: NotPortedView(route: route)
        }
    }

    @ViewBuilder
    private func serverView(serverID: String) -> some View {
        // One identity per server + route, like React's `${server.id}-${view}` key.
        Group {
            switch app.route {
            case .console: ConsoleView(serverID: serverID)
            case .dashboard: DashboardView(serverID: serverID)
            case .files: FilesView(serverID: serverID)
            case .users: UsersView(serverID: serverID)
            case .backups: BackupsView(serverID: serverID)
            case .plugins:
                if let server = app.servers.first(where: { $0.id == serverID }) {
                    PluginsView(model: app.plugins(for: server))
                }
            default: NotPortedView(route: app.route)
            }
        }
        .id("\(serverID)-\(app.route.rawValue)")
    }

    /// No server yet, or none selected (React CONTENT-noserver-*), as the standard
    /// empty-state view. Add Server is offered only when there is no server at
    /// all; otherwise the sidebar's button is the one way to add.
    private var noServerState: some View {
        ContentUnavailableView {
            Label(
                app.servers.isEmpty ? L10n.t("server.list.emptyTitle") : L10n.t("native.content.selectServer"),
                systemImage: "server.rack"
            )
        } actions: {
            if app.servers.isEmpty {
                Button(L10n.t("nav.addServer")) {
                    app.activeSheet = .addServerChoice
                }
                .glassButtonStyle(prominent: true)
            }
        }
    }
}

/// React `ContentState`: a centered single line with an optional action.
struct ContentStateView<Action: View>: View {
    let title: String
    let action: Action

    init(title: String, @ViewBuilder action: () -> Action) {
        self.title = title
        self.action = action()
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(.secondary)
            action
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension ContentStateView where Action == EmptyView {
    init(title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// Placeholder for screens that a later phase ports.
struct NotPortedView: View {
    let route: AppRoute

    var body: some View {
        ContentUnavailableView(
            L10n.t(route.labelKey),
            systemImage: route.symbol,
            description: Text(L10n.t("native.notPorted"))
        )
    }
}

extension AppRoute {
    /// Routes whose screen is a SwiftUI Table (NSTableView underneath).
    var hostsTable: Bool { self == .files || self == .backups }
}
