// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Observation

/// Shared UI state of the main window (the features of React's `serverStore` + `uiStore`).
@MainActor
@Observable
final class AppState {
    enum ServersLoad: Equatable {
        case loading
        case loaded
        case failed(CoreError)
    }

    // MARK: Servers

    private(set) var servers: [ServerProfile] = []
    private(set) var serversLoad: ServersLoad = .loading
    var selectedServerID: String?

    /// False only when the list was read and is empty.
    var mayHaveServers: Bool { serversLoad != .loaded || !servers.isEmpty }

    var selectedServer: ServerProfile? {
        guard let selectedServerID else { return nil }
        return servers.first { $0.id == selectedServerID }
    }

    // MARK: Files

    /// Each server's Files state, shared by the Files view and the window toolbar.
    @ObservationIgnored private var filesHosts: [String: FilesHost] = [:]

    /// The Plugins view's state for the selected server, made when the view is entered and
    /// dropped when it is left, so each visit starts fresh as before.
    @ObservationIgnored private var pluginsCache: (serverID: String, model: PluginsModel)?

    func plugins(for server: ServerProfile) -> PluginsModel {
        if let cache = pluginsCache, cache.serverID == server.id { return cache.model }
        let model = PluginsModel(server: server)
        pluginsCache = (server.id, model)
        return model
    }

    /// The Plugins view's state while it shows, so the window toolbar puts its switches before
    /// the server controls. Known from the route itself (not from the view appearing), so the
    /// switches join the toolbar in the same update as the view: added a pass later, they
    /// changed the toolbar while AppKit laid it out and the app crashed.
    var shownPlugins: PluginsModel? {
        guard route == .plugins, let server = selectedServer else { return nil }
        return plugins(for: server)
    }

    func files(for serverID: String) -> FilesHost {
        if let host = filesHosts[serverID] { return host }
        let host = FilesHost(
            serverID: serverID,
            serverName: { [weak self] in self?.servers.first { $0.id == serverID }?.name ?? "" })
        filesHosts[serverID] = host
        return host
    }

    // MARK: Navigation (React uiStore)

    private(set) var route: AppRoute = .dashboard {
        didSet { if route != .plugins { pluginsCache = nil } }
    }
    private(set) var previousRoute: AppRoute?

    /// Same rule as React `setCurrentView`: remember the previous view on change.
    func navigate(to newRoute: AppRoute) {
        // Properties and General Settings live in the Server Settings window.
        switch newRoute {
        case .properties: return openSettings(.properties(.game))
        case .generalSettings: return openServerSettings(section: .server)
        default: break
        }
        guard newRoute != route, !holdForUnsavedEditor(.route(newRoute)) else { return }
        previousRoute = route
        route = newRoute
    }

    /// Makes another server active, asking first when the editor has unsaved changes.
    func selectServer(_ id: String) {
        guard id != selectedServerID, !holdForUnsavedEditor(.server(id)) else { return }
        selectedServerID = id
    }

    /// React `returnToPreviousView`: back to the previous view, or the dashboard
    /// when there is none or it would be the settings screen itself.
    func returnToPreviousView() {
        guard !holdForUnsavedEditor(.previousView) else { return }
        let target = previousRoute ?? .dashboard
        previousRoute = route
        route = target
    }

    /// Next/previous view in sidebar order (Ctrl+Tab / Ctrl+Shift+Tab).
    func cycleServerView(forward: Bool) {
        let views = AppRoute.serverViews
        let index = views.firstIndex(of: route) ?? 0
        let next = (index + (forward ? 1 : views.count - 1)) % views.count
        navigate(to: views[next])
    }

    // MARK: Unsaved editor (FILE-005)

    /// A navigation held back until the user saves or discards the editor's changes.
    enum PendingLeave: Equatable {
        case route(AppRoute)
        case server(String)
        case previousView
        /// The editor's own Close button.
        case closeEditor
        /// The main window's close button, or ⌘W.
        case closeWindow
    }

    /// The file editor has unsaved changes; switching views or servers asks first.
    var hasUnsavedEditor = false
    /// The Settings window has unsaved server settings; quitting asks first.
    @ObservationIgnored var hasUnsavedSettings = false
    /// The editor is saving; navigation waits until it finishes.
    var isEditorSaving = false
    /// Shown by the editor as the Save / Discard / Cancel alert.
    var pendingLeave: PendingLeave?

    /// Closes the main window; set while it is open.
    @ObservationIgnored var closeWindow: () -> Void = {}

    /// False while the editor asks about its unsaved changes, or saves.
    func mayCloseWindow() -> Bool { !holdForUnsavedEditor(.closeWindow) }

    /// True when the navigation must wait for the editor.
    private func holdForUnsavedEditor(_ leave: PendingLeave) -> Bool {
        guard hasUnsavedEditor || isEditorSaving else { return false }
        if !isEditorSaving { pendingLeave = leave }
        return true
    }

    /// Carries out a navigation after the editor saved or discarded its changes.
    func performLeave(_ leave: PendingLeave) {
        hasUnsavedEditor = false
        pendingLeave = nil
        switch leave {
        case .route(let route): navigate(to: route)
        case .server(let id): selectServer(id)
        case .previousView: returnToPreviousView()
        case .closeEditor: break
        case .closeWindow: closeWindow()
        }
    }

    // MARK: Chrome

    /// React's ⌘K command palette (CMDK-* features): views, server actions, servers.
    /// It is not a toolbar search field: AppKit's toolbar customization sheet
    /// crashes while it measures an NSSearchToolbarItem.
    var isPaletteOpen = false

    /// Bumped when automatic backups changed a server's catalog; the Backups view reloads.
    private(set) var backupsRevision: [String: Int] = [:]

    func backupsChanged(_ serverID: String) {
        backupsRevision[serverID, default: 0] += 1
    }

    /// Bumped when the assistant may have changed a server's files; the Files view lists its folder again.
    private(set) var filesRevision: [String: Int] = [:]

    func filesChanged(_ serverID: String) {
        filesRevision[serverID, default: 0] += 1
    }

    /// Set to open (or bring forward) the Settings window; the window clears it.
    var settingsRequest: SettingsRequest?

    /// Opens the Settings window on `page` (⌘, opens the App tile).
    func openSettings(_ page: SettingsPage = SettingsSection.app.firstPage, serverID: String? = nil) {
        settingsRequest = SettingsRequest(serverID: serverID ?? selectedServerID, page: page)
    }

    /// Opens the Settings window on a server's settings (⌘;, the toolbar gear).
    func openServerSettings(serverID: String? = nil, section: SettingsSection = .server) {
        openSettings(section.firstPage, serverID: serverID)
    }

    /// The one sheet shown at a time.
    var activeSheet: ActiveSheet?

    // MARK: Loading

    /// Loads the server list. When the selected server no longer exists (or none is
    /// selected), the first server becomes selected (React
    /// `use-server-runtime-listeners` and the delete flow).
    func reloadServers(selectFirstIfMissing: Bool = true) async {
        do {
            let loaded = try await CoreClient.servers()
            servers = loaded
            serversLoad = .loaded
            if selectFirstIfMissing, selectedServer == nil {
                selectedServerID = loaded.first?.id
            }
        } catch {
            serversLoad = .failed(error)
        }
    }

    /// Test and capture seam: replaces the list without calling the core.
    func setServersForPreview(_ list: [ServerProfile], selected: String?) {
        servers = list
        serversLoad = .loaded
        selectedServerID = selected
    }
}

/// Sheets presented from the shell. Only one is visible at a time.
enum ActiveSheet: Identifiable, Equatable {
    case addServerChoice
    case addServer
    case importServer
    case serverEula(serverID: String)
    case appUpdate
    case javaManager
    case versionUpgrade(serverID: String)

    var id: String {
        switch self {
        case .addServerChoice: "addServerChoice"
        case .addServer: "addServer"
        case .importServer: "importServer"
        case .serverEula(let serverID): "serverEula-\(serverID)"
        case .appUpdate: "appUpdate"
        case .javaManager: "javaManager"
        case .versionUpgrade(let serverID): "versionUpgrade-\(serverID)"
        }
    }
}
