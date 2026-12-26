// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import FilesKit
    import MCVectorCore
    import SwiftUI

    extension CaptureState {
        /// FILES-toolbar-customize: the Files view with Customize Toolbar… open.
        @MainActor
        static func showFilesToolbarEditor(app: AppState) async {
            app.navigate(to: .files)
            guard let server = app.selectedServerID else { return }
            try? await Task.sleep(for: .seconds(0.9))
            app.files(for: server).model.isCustomizingToolbar = true
        }

        /// VERIFY-rename: Rename… in the real Files view, whose sheet selects the name without
        /// its extension and keeps it selected once the focus has settled.
        @MainActor
        static func verifyRenameSelection(app: AppState, feedback: FeedbackCenter) async {
            app.navigate(to: .files)
            guard let server = app.selectedServerID else { return }
            let files = app.files(for: server).model
            try? await Task.sleep(for: .seconds(0.9))
            for (name, expected) in [("eula.txt", "eula"), ("server.properties", "server"), ("config", "config")] {
                let rename = Task { await files.rename(name) }
                let selections = await promptSelections()
                check(
                    "rename: \(name) selects \(expected)", selections.last == expected,
                    "selected in turn: \(selections)")
                feedback.finishPrompt(nil)
                await rename.value
                try? await Task.sleep(for: .seconds(0.5))
            }
        }

        /// What the open prompt's field has selected, each time it changes in two seconds:
        /// the sheet can move the focus after the field is up.
        @MainActor
        private static func promptSelections() async -> [String] {
            var seen: [String] = []
            for _ in 0..<100 {
                try? await Task.sleep(for: .milliseconds(20))
                let editor = NSApp.windows.lazy.compactMap { $0.attachedSheet?.firstResponder as? NSTextView }.first
                guard let editor else { continue }
                let selected = (editor.string as NSString).substring(with: editor.selectedRange())
                if seen.last != selected { seen.append(selected) }
            }
            return seen
        }

        /// FILES-new, -move, -activity, -trashed, -rename, -filter: the Files view
        /// with one of its popovers, sheets or the search field open.
        @MainActor
        static func showFilesAction(_ id: String, app: AppState) async {
            if id == "FILES-zip" {
                // A real archive of the config folder, selected so Extract is available.
                if let server = app.selectedServerID,
                    let archive = try? await CoreClient.compressFileEntries(
                        serverID: server, parent: "", names: ["config"])
                {
                    FilesView.capturePreset = .init(selection: [archive])
                }
                app.navigate(to: .files)
                return
            }
            FilesView.capturePreset = .init(selection: ["config"])
            app.navigate(to: .files)
            guard let server = app.selectedServerID else { return }
            let files = app.files(for: server).model
            try? await Task.sleep(for: .seconds(0.9))
            switch id {
            case "FILES-new": files.isShowingNew = true
            case "FILES-move": files.requestMove(["config"])
            case "FILES-activity":
                files.activity = FileActivity(
                    anchor: .row("config"),
                    message: L10n.t(
                        "native.files.activity.compressing",
                        ["subject": L10n.t("native.files.quoted", ["name": "config"])]),
                    state: .running)
            case "FILES-trashed":
                files.activity = FileActivity(
                    anchor: .folder,
                    message: L10n.t(
                        "native.files.activity.trashed",
                        ["subject": L10n.t("native.files.quoted", ["name": "notes.txt"])]),
                    state: .done)
            case "FILES-rename": Task { await files.rename("server.properties") }
            case "FILES-trash-confirm": Task { await files.trash(["config"]) }
            default:
                files.isFiltering = true
                files.filter = "con"
            }
        }
    }
#endif
