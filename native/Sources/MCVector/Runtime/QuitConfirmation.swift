// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit

/// "Quit MC-Vector?" while servers run (React `use-exit-confirmation`). Unlike
/// React, ⌘Q asks too, because both paths reach `applicationShouldTerminate`.
@MainActor
enum QuitConfirmation {
    /// True when the user chose Quit.
    static func run() -> Bool {
        let alert = confirmationAlert(
            message: L10n.t("server.exit.title"),
            informative: L10n.t("server.exit.description"),
            confirm: L10n.t("server.exit.confirm"))
        return isConfirm(alert.runModal())
    }

    /// "Discard unsaved changes?" when the file editor has unsaved edits (FILE-005).
    /// True when the user chose to discard them and quit.
    static func discardUnsavedEdits() -> Bool { discard("native.files.editor.quitDescription") }

    /// The same question for server settings that were changed but not saved.
    static func discardUnsavedSettings() -> Bool { discard("native.settings.quitDescription") }

    private static func discard(_ description: String) -> Bool {
        let alert = confirmationAlert(
            message: L10n.t("unsavedChanges.title"),
            informative: L10n.t(description),
            confirm: L10n.t("native.files.editor.discardAndQuit"))
        return isConfirm(alert.runModal())
    }

    /// The warning alert: the destructive confirm button first, Cancel second.
    static func confirmationAlert(message: String, informative: String, confirm: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = informative
        let button = alert.addButton(withTitle: confirm)
        button.hasDestructiveAction = true
        alert.addButton(withTitle: L10n.t("common.cancel"))
        return alert
    }

    /// True when the first button, the confirm one, was chosen.
    static func isConfirm(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertFirstButtonReturn
    }
}
