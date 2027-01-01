// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import Testing

@testable import MCVector

/// QuitConfirmation's alerts, built without running them: the confirm button is
/// the destructive first button, Cancel is second, and only the first answers yes.
@Suite("QuitConfirmation")
@MainActor
struct QuitConfirmationTests {
    @Test func theConfirmButtonComesFirstAndIsDestructiveAndCancelIsSecond() {
        let alert = QuitConfirmation.confirmationAlert(
            message: "Quit MC-Vector?", informative: "Servers keep running.", confirm: "Quit")

        #expect(alert.alertStyle == .warning)
        #expect(alert.messageText == "Quit MC-Vector?")
        #expect(alert.informativeText == "Servers keep running.")
        #expect(alert.buttons.map(\.title) == ["Quit", L10n.t("common.cancel")])
        #expect(alert.buttons[0].hasDestructiveAction)
        #expect(!alert.buttons[1].hasDestructiveAction)
    }

    @Test func eachQuestionSaysWhatQuittingDoes() {
        let servers = QuitConfirmation.runningServers
        #expect(servers.messageText == L10n.t("server.exit.title"))
        #expect(servers.informativeText == L10n.t("server.exit.description"))
        #expect(servers.buttons.first?.title == L10n.t("server.exit.confirm"))

        let settings = QuitConfirmation.unsavedSettings
        #expect(settings.messageText == L10n.t("unsavedChanges.title"))
        #expect(settings.informativeText == L10n.t("native.settings.quitDescription"))
        #expect(settings.buttons.first?.title == L10n.t("native.files.editor.discardAndQuit"))
    }

    @Test func onlyTheFirstButtonQuits() {
        #expect(QuitConfirmation.isConfirm(.alertFirstButtonReturn))
        #expect(!QuitConfirmation.isConfirm(.alertSecondButtonReturn))
        #expect(!QuitConfirmation.isConfirm(.stop))
    }

    @Test func everyKeyTheAlertsUseHasJapaneseText() {
        let keys = [
            "server.exit.title", "server.exit.description", "server.exit.confirm", "common.cancel",
            "unsavedChanges.title", "native.files.editor.quitDescription", "native.files.editor.discardAndQuit",
            "native.settings.quitDescription",
        ]
        for key in keys {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
