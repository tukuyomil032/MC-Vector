// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

extension View {
    /// Window title and toolbar of the detail column: the view name as the title,
    /// the server name as the subtitle, server actions and settings as toolbar items.
    func serverToolbar() -> some View {
        modifier(ServerToolbar())
    }
}

struct ServerToolbar: ViewModifier {
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(AssistantPresentation.self) private var assistant

    func body(content: Content) -> some View {
        if filesModel == nil {
            content
                .navigationTitle(L10n.t(app.route.titleKey))
                .navigationSubtitle(app.route.isServerView ? (app.selectedServer?.name ?? "") : "")
                // Branch to omit the customizable toolbar registration entirely.
                // Detail identity changes only when entering or leaving the browser.
                .toolbar(id: "mcvector.main") {
                    // A view's switches come first so the server controls stay at the right edge.
                    if app.route == .plugins, let plugins = app.shownPlugins {
                        PluginsToolbarSwitches(model: plugins)
                    }
                    serverActions(showsServerActions ? app.selectedServer : nil)
                    assistantActions
                    ToolbarItem(id: "server.settings", placement: .primaryAction) {
                        // Server Settings for the selected server (⌘;). The app's own
                        // settings stay in the app menu (⌘,), as on macOS.
                        Button {
                            app.openServerSettings()
                        } label: {
                            Label(L10n.t("nav.settings"), systemImage: "gearshape")
                        }
                        .help(L10n.t("native.serverSettings.open"))
                    }
                }
        } else {
            content
        }
    }

    /// The AI assistant: open and close. Hidden before
    /// macOS 26, where the assistant does not run.
    @ToolbarContentBuilder
    private var assistantActions: some CustomizableToolbarContent {
        ToolbarItem(id: "assistant.open", placement: .primaryAction) {
            if #available(macOS 26, *) {
                Button {
                    assistant.toggleOpen()
                } label: {
                    Label(L10n.t("native.assistant.title"), systemImage: "sparkles")
                        .symbolEffect(.bounce, value: assistant.isOpen)
                }
                .help(L10n.t(assistant.isOpen ? "native.assistant.close" : "native.assistant.open"))
            }
        }
        // Switching between the panel and the window is the assistant's own toolbar button
        // (AssistantContent), over the panel or in the window.
    }

    /// The selected server's files while the file browser (not the editor) shows.
    private var filesModel: FilesModel? { Self.filesModel(app) }

    private var showsServerActions: Bool { Self.showsServerActions(app) }

    /// The selected server's files while the file browser (not the editor)
    /// shows: it puts its own Finder-style bar in the toolbar row then.
    static func filesModel(_ app: AppState) -> FilesModel? {
        guard app.route == .files, let server = app.selectedServer else { return nil }
        let model = app.files(for: server.id)
        return model.openedFile == nil ? model : nil
    }

    /// ▶ ↻ ■ show on a server's views while a server is selected.
    static func showsServerActions(_ app: AppState) -> Bool {
        app.route.isServerView && app.selectedServer != nil
    }

    // Same enabling rules as React AppMainHeader: start when stopped or
    // crashed, restart and stop when running, nothing while changing.
    @ToolbarContentBuilder
    private func serverActions(_ selected: ServerProfile?) -> some CustomizableToolbarContent {
        let serverID = selected?.id ?? ""
        let status = runtime.status(of: serverID)
        ToolbarItem(id: "server.start", placement: .primaryAction) {
            if let download = runtime.javaDownload, download.serverID == serverID {
                // The Java a waiting start needs is downloading.
                ProgressView(value: download.fraction ?? 0)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                    .help(L10n.t("native.java.downloading", ["major": download.major]))
                    .animation(Motion.value, value: download.fraction)
            } else {
                Button {
                    Task { await runtime.start(serverID) }
                } label: {
                    Label(L10n.t("server.actions.start"), systemImage: "play.fill")
                        .symbolEffect(.bounce, value: status == "online")
                }
                .help(L10n.t("server.actions.start"))
                .disabled(selected == nil || !ServerStatusStyle.canStart(status))
            }
        }
        ToolbarItem(id: "server.restart", placement: .primaryAction) {
            Button {
                Task { await runtime.restart(serverID) }
            } label: {
                Label(L10n.t("server.actions.restart"), systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, isActive: status == "restarting")
            }
            .help(L10n.t("server.actions.restart"))
            .disabled(status != "online")
        }
        ToolbarItem(id: "server.stop", placement: .primaryAction) {
            Button {
                Task { await runtime.stop(serverID) }
            } label: {
                Label(L10n.t("server.actions.stop"), systemImage: "stop.fill")
                    .symbolEffect(.bounce, value: status == "offline")
            }
            .help(L10n.t("server.actions.stop"))
            .disabled(status != "online")
        }
    }
}
