// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// ▶ ↻ ■ ⚙ for the Files toolbar's » menu, with the window toolbar's
/// enabling rules (ServerToolbar): the Files view keeps its toolbar row for
/// Finder's buttons.
struct FilesServerActions: View {
    let serverID: String
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime

    var body: some View {
        let status = runtime.status(of: serverID)
        Section(L10n.t("native.files.overflowServer")) {
            Button(L10n.t("server.actions.start"), systemImage: "play.fill") {
                Task { await runtime.start(serverID) }
            }
            .disabled(
                !Self.canStart(status: status, downloadingJavaFor: runtime.javaDownload?.serverID, serverID: serverID))
            Button(L10n.t("server.actions.restart"), systemImage: "arrow.clockwise") {
                Task { await runtime.restart(serverID) }
            }
            .disabled(!Self.isOnline(status))
            Button(L10n.t("server.actions.stop"), systemImage: "stop.fill") {
                Task { await runtime.stop(serverID) }
            }
            .disabled(!Self.isOnline(status))
            Button(L10n.t("nav.settings"), systemImage: "gearshape") { app.openServerSettings() }
        }
    }

    /// ▶ waits while this server's Java is downloading.
    static func canStart(status: String, downloadingJavaFor download: String?, serverID: String) -> Bool {
        ServerStatusStyle.canStart(status) && download != serverID
    }

    /// ↻ and ■ need a running server.
    nonisolated static func isOnline(_ status: String) -> Bool { status == "online" }
}
