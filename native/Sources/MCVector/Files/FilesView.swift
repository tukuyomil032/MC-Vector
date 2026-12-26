// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The Files view: FilesKit's browser with what this app knows about servers,
/// or the editor (or the NBT viewer) when a file is open. The state they share
/// is the server's FilesHost.
struct FilesView: View {
    let serverID: String
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback

    private var host: FilesHost { app.files(for: serverID) }
    private var model: FilesModel { host.model }
    private var server: ServerProfile? { app.servers.first { $0.id == serverID } }

    var body: some View {
        @Bindable var host = host
        ZStack {
            if let openedFile = host.openedFile, openedFile.isNbt {
                NbtTreeView(serverID: serverID, file: openedFile) {
                    withAnimation(Motion.standard) { host.openedFile = nil }
                }
                .transition(.motionFade)
            } else if let openedFile = host.openedFile {
                // The browser lists the folder again when it comes back.
                FileEditorView(
                    serverID: serverID, file: openedFile, software: server?.software, version: server?.version
                ) {
                    withAnimation(Motion.standard) { host.openedFile = nil }
                }
                // Fade only: moving the AppKit text view each frame makes the
                // window's constraint passes loop, like the table.
                .transition(.motionFade)
            } else {
                browser.transition(.motionFade)
            }
        }
        .sheet(item: $host.validationReport) { report in
            FilesValidationSheet(report: report) { line in model.open(report.name, atLine: line) }
        }
        .animation(Motion.standard, value: host.openedFile)
        .onChange(of: model.items) { host.openPendingFile() }
        // FilesKit does not watch the folder. The browser lists it itself when the editor closes.
        .onChange(of: app.filesRevision[serverID]) {
            if host.openedFile == nil { Task { await model.reload() } }
        }
        .onAppear { host.feedback = feedback }
        #if DEBUG
            .onAppear { applyCapturePreset() }
        #endif
    }

    private var browser: some View {
        let host = host
        let serverID = serverID
        return FilesBrowser(model: model)
            .filesFacts { entry, path in
                await MinecraftFacts.load(serverID: serverID, relative: path, row: entry)?.filesFacts ?? []
            }
            .filesActions([
                FilesAction(
                    // Saved in the user's toolbar layout.
                    id: "validate", title: L10n.t("native.files.toolbarValidate"), symbol: "checkmark.seal",
                    isEnabled: FilesHost.canValidate,
                    run: { entries in
                        guard let name = entries.first?.name else { return }
                        Task { await host.checkFormat(name) }
                    })
            ])
            .filesOverflowMenu { FilesServerActions(serverID: serverID) }
    }

    #if DEBUG
        /// Capture tooling: opens a folder, selects rows or opens a file.
        struct CapturePreset {
            var path: [String] = []
            var selection: Set<String> = []
            /// A file name inside `path` to open in the editor.
            var openFile: String?
            var viewMode: FilesViewMode?
            var grouping: FilesGrouping?
        }

        static var capturePreset: CapturePreset?

        private func applyCapturePreset() {
            guard let preset = Self.capturePreset else { return }
            Self.capturePreset = nil
            let model = model
            model.navigate(to: preset.path, recordHistory: false)
            // Captures share the app's defaults: show the layout without keeping it.
            let defaults = UserDefaults.standard
            let saved = defaults.dictionaryRepresentation().filter {
                $0.key.hasPrefix("files.view") || $0.key == FilesPreferences().groupingKey
            }
            if let mode = preset.viewMode { model.viewMode = mode }
            if let grouping = preset.grouping { model.grouping = grouping }
            for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix("files.view") || key == FilesPreferences().groupingKey {
                defaults.removeObject(forKey: key)
            }
            for (key, value) in saved { defaults.set(value, forKey: key) }
            host.pendingOpen = preset.openFile
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                model.selection = preset.selection
            }
        }
    #endif
}
