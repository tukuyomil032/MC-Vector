// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import GlassKit
import MCVectorCore
import SwiftUI

/// The Files view: the Files toolbar over the current folder and Finder's path
/// bar under it, or the editor when a file is open. File actions live in the
/// toolbar, the right-click menu and the View and Go menus; the state they
/// share is the server's FilesModel.
struct FilesView: View {
    let serverID: String
    @Environment(AppState.self) private var app
    @Environment(FeedbackCenter.self) private var feedback
    @Bindable private var toolbarLayout = ToolbarLayout.files
    /// The detail column's width; the toolbar's right side folds by it.
    @State private var contentWidth: CGFloat = 1100
    @State private var isSearchExpanded = false

    private var model: FilesModel { app.files(for: serverID) }
    private var server: ServerProfile? { app.servers.first { $0.id == serverID } }
    private var serverName: String { server?.name ?? L10n.t("native.files.servers") }

    var body: some View {
        @Bindable var model = model
        ZStack {
            if let openedFile = model.openedFile, openedFile.isNbt {
                NbtTreeView(serverID: serverID, file: openedFile) {
                    withAnimation(Motion.standard) { model.openedFile = nil }
                }
                .transition(.motionFade)
            } else if let openedFile = model.openedFile {
                FileEditorView(
                    serverID: serverID, file: openedFile, software: server?.software, version: server?.version
                ) {
                    withAnimation(Motion.standard) { model.openedFile = nil }
                    Task { await model.reload() }
                }
                // Fade only: moving the AppKit text view each frame makes the
                // window's constraint passes loop, like the table.
                .transition(.motionFade)
            } else {
                browser
                    .transition(.motionFade)
                    .toolbar { toolbarContent }
                    .toolbar(removing: .title)
                    // A right-click in the toolbar row offers Customize Toolbar…, as Finder does.
                    .background {
                        ToolbarCustomizeMenuHost(title: L10n.t("native.files.menu.customizeToolbar")) {
                            model.isCustomizingToolbar = true
                        }
                    }
                    // Not a sheet: the toolbar stays live, so buttons can be dropped on it.
                    .toolbarEditorPopover(isPresented: $model.isCustomizingToolbar) {
                        FilesToolbarEditor(layout: toolbarLayout) { model.isCustomizingToolbar = false }
                    }
            }
        }
        // The right side folds by the window's width, as Finder's does. The new width is
        // applied after the current layout pass: changing the toolbar's items while AppKit
        // lays the toolbar out (the assistant's panel opening narrows this column) made
        // NSToolbarItemViewer throw and the app crash.
        .onGeometryChange(for: CGFloat.self) {
            $0.size.width
        } action: { width in
            Task { @MainActor in
                if contentWidth != width { contentWidth = width }
            }
        }
        .onChange(of: model.openedFile) { _, opened in
            if opened != nil { model.isCustomizingToolbar = false }
        }
        .onDisappear { model.isCustomizingToolbar = false }
        .sheet(item: $model.validationReport) { report in
            FilesValidationSheet(report: report) { line in model.open(report.name, atLine: line) }
        }
        .animation(Motion.standard, value: model.openedFile)
        .task(id: model.path) { await model.reload() }
        .onChange(of: model.showsHidden) {
            model.selection = Self.visibleSelection(model.selection, showsHidden: model.showsHidden)
        }
        .onAppear { model.feedback = feedback }
        .sheet(item: $model.moveRequest) { request in
            MoveDestinationSheet(serverID: serverID, serverName: server?.name ?? "", request: request) { target in
                Task { await model.move(request.entries, to: target) }
            }
        }
        #if DEBUG
            .onAppear { applyCapturePreset() }
        #endif
    }

    /// The two sides of the flexible space, each a bar of its own.
    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        let left = bar(.left)
        let right = bar(.right)
        if #available(macOS 26, *) {
            ToolbarItem(placement: .navigation) { left }.sharedBackgroundVisibility(.hidden)
            ToolbarSpacer(.flexible)
            ToolbarItem(placement: .primaryAction) { right }.sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .navigation) { left }
            ToolbarItem(placement: .primaryAction) { right }
        }
    }

    private func bar(_ side: FilesToolbar.Side) -> FilesToolbar {
        FilesToolbar(
            side: side, model: model, layout: toolbarLayout, serverName: serverName,
            windowWidth: contentWidth, isSearchExpanded: $isSearchExpanded)
    }

    /// The folder in its view and the path bar. Search is always on the
    /// toolbar (⌘F widens it); ⌘C, ⌘V and ⌘Z act on files here and on text
    /// in a field.
    private var browser: some View {
        VStack(spacing: 0) {
            // Not animated: an animation that reaches the AppKit table keeps it re-measuring.
            layout
            FilesPathBar(model: model, serverName: serverName)
        }
        .background { FilesShortcuts(model: model) }
        .onCommand(#selector(NSText.copy(_:))) { model.copyItems(model.selection) }
        .onCommand(#selector(NSText.paste(_:))) { Task { await model.paste(move: false) } }
        .onCommand(Selector(("undo:"))) { if model.undoManager.canUndo { model.undoManager.undo() } }
        .onCommand(Selector(("redo:"))) { if model.undoManager.canRedo { model.undoManager.redo() } }
        // The View and Go menus act on this model while the browser shows.
        .focusedSceneValue(\.filesModel, model)
    }

    /// Hiding dotfiles also deselects them, so actions never reach rows the
    /// user cannot see.
    nonisolated static func visibleSelection(_ selection: Set<String>, showsHidden: Bool) -> Set<String> {
        showsHidden ? selection : selection.filter { !$0.hasPrefix(".") }
    }

    // MARK: Layouts

    /// The current folder in its view, cross-fading when the view changes.
    private var layout: some View {
        ZStack {
            switch model.viewMode {
            case .icons: FilesIconGridView(model: model).transition(.motionFade)
            case .list: FilesListView(model: model).transition(.motionFade)
            case .columns: FilesColumnView(model: model).transition(.motionFade)
            case .gallery: FilesGalleryView(model: model).transition(.motionFade)
            }
        }
        .animation(Motion.standard, value: model.viewMode)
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
                $0.key.hasPrefix("files.view") || $0.key == FilesGrouping.storageKey
            }
            if let mode = preset.viewMode { model.viewMode = mode }
            if let grouping = preset.grouping { model.grouping = grouping }
            for key in defaults.dictionaryRepresentation().keys
            where key.hasPrefix("files.view") || key == FilesGrouping.storageKey {
                defaults.removeObject(forKey: key)
            }
            for (key, value) in saved { defaults.set(value, forKey: key) }
            model.pendingOpen = preset.openFile
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                model.selection = preset.selection
            }
        }
    #endif
}
