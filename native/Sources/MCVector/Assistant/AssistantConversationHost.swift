// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import GlassKit
import MCVectorAssistant
import MCVectorCore
import SwiftUI

/// One server's conversation with the assistant, or the "new server" conversation when no
/// server is selected. The same conversation shows in the panel and in the window.
struct AssistantConversationHost: View {
    let serverID: String?

    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @Environment(AssistantPresentation.self) private var assistant

    var body: some View {
        let sessions = sessions
        Group {
            switch sessions.state(for: serverID) {
            case .ready(let session):
                AssistantChatView(
                    runtime: session.runtime,
                    serverRoot: server?.path ?? "",
                    serverName: server?.name ?? L10n.t("native.assistant.newServer")
                )
                .environment(session.model)
                // Install cards pick a version from the same list as the Plugins screen.
                .environment(\.assistantPluginVersionPicker) { versions, selection in
                    AnyView(
                        PluginVersionList(
                            choices: versions.map(PluginVersionChoice.init(preview:)), selection: selection,
                            maxVisibleRows: 4))
                }
                .assistantGlassFollowsGlassKit()
            case .failed(let message):
                failure(message, sessions: sessions)
            case .starting, nil:
                ProgressView(L10n.t("native.assistant.preparing"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: serverID) { sessions.ensureSession(for: serverID) }
    }

    private var server: ServerProfile? {
        serverID.flatMap { id in app.servers.first { $0.id == id } }
    }

    private var sessions: AssistantSessions { assistant.sessions(app: app, runtime: runtime) }

    private func failure(_ message: String, sessions: AssistantSessions) -> some View {
        ContentUnavailableView {
            Label(L10n.t("native.assistant.startFailed"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button(L10n.t("native.assistant.retry")) { sessions.retry(for: serverID) }
                .glassButtonStyle(prominent: true)
            Button(L10n.t("native.assistant.openSettings")) { app.openSettings(.app(.assistant)) }
                .glassButtonStyle()
        }
    }
}

extension AssistantPresentation {
    /// Made once and kept on the presentation, which outlives the panel and the window.
    @MainActor
    func sessions(app: AppState, runtime: ServerRuntime) -> AssistantSessions {
        if let existing = sessionsStorage as? AssistantSessions { return existing }
        let made = AssistantSessions(app: app, runtime: runtime, settings: settings)
        sessionsStorage = made
        return made
    }
}
