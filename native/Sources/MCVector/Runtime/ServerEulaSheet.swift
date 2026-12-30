// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// "Accept the Minecraft EULA?" before a start or restart (React ServerEulaModal).
struct ServerEulaSheet: View {
    let serverID: String
    @Environment(AppState.self) private var app
    @Environment(ServerRuntime.self) private var runtime
    @State private var agreed = false
    @State private var isSaving = false
    @State private var failed = false

    private static let eulaURL = URL(string: "https://www.minecraft.net/eula")!

    var body: some View {
        Form {
            FormTitle(text: L10n.t("server.eula.title"))
            Section {
                Link(destination: Self.eulaURL) {
                    Label(L10n.t("server.eula.openLink"), systemImage: "arrow.up.right.square")
                }
                Toggle(L10n.t("server.eula.consentLabel"), isOn: $agreed)
                    .disabled(isSaving)
            } footer: {
                if failed { FieldError(L10n.t("server.eula.writeError")).transition(.motionRise) }
            }
        }
        .formStyle(.grouped)
        .animation(Motion.standard, value: failed)
        .animation(Motion.snappy, value: agreed)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 480)
        .interactiveDismissDisabled(isSaving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L10n.t("common.cancel")) {
                    runtime.declineEula()
                    app.activeSheet = nil
                }
                .glassButtonStyle()
                .disabled(!ServerEulaRules.canCancel(isSaving: isSaving))
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.t(ServerEulaRules.acceptKey(isSaving: isSaving))) {
                    Task { await accept() }
                }
                .glassButtonStyle(prominent: true)
                .disabled(!ServerEulaRules.canAccept(agreed: agreed, isSaving: isSaving))
            }
        }
    }

    /// Saves eula.txt while the sheet is open, so a failure is shown here;
    /// then closes it and runs the waiting start or restart.
    private func accept() async {
        isSaving = true
        failed = false
        guard ServerEulaRules.writeAcceptance(serverID: serverID) else {
            isSaving = false
            failed = true
            return
        }
        app.activeSheet = nil
        await runtime.resumeAfterEula()
    }
}

/// The EULA sheet's rules, apart from its view.
enum ServerEulaRules {
    /// Accept needs the consent box ticked and nothing in progress.
    static func canAccept(agreed: Bool, isSaving: Bool) -> Bool {
        agreed && !isSaving
    }

    static func acceptKey(isSaving: Bool) -> String {
        isSaving ? "server.eula.saving" : "server.eula.acceptAndStart"
    }

    /// Cancel is not offered while eula.txt is being written.
    static func canCancel(isSaving: Bool) -> Bool {
        !isSaving
    }

    /// Writes `eula=true` into the server's eula.txt. False when the core could not.
    static func writeAcceptance(serverID: String) -> Bool {
        do throws(CoreError) {
            try CoreClient.acceptServerEula(id: serverID)
            return true
        } catch {
            return false
        }
    }
}
