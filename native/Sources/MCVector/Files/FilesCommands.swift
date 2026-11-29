// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

extension FocusedValues {
    /// Set while the Files view is active so its commands follow the focused server.
    @Entry var filesModel: FilesModel?
}

/// Finder-style commands for the focused Files view.
struct FilesCommands: Commands {
    @FocusedValue(\.filesModel) private var model

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(L10n.t("native.files.toolbarNewFolderWithSelection")) {
                guard let model else { return }
                Task { await model.newFolderWithSelection(model.selection) }
            }
            .keyboardShortcut("n", modifiers: [.command, .control])
            .disabled(model?.selection.isEmpty != false || model?.isBusy == true)
        }

        // ⌘C and ⌘V are the standard items: the file list answers them
        // (FilesView's onCommand), a text field keeps its own.
        CommandGroup(after: .pasteboard) {
            Button(L10n.t("native.files.pasteMove")) {
                guard let model else { return }
                Task { await model.paste(move: true) }
            }
            .keyboardShortcut("v", modifiers: [.command, .option])
            .disabled(model == nil || model?.isBusy == true)
        }

        CommandGroup(after: .toolbar) {
            Group {
                ForEach(FilesViewMode.allCases) { mode in
                    Toggle(isOn: viewModeBinding(mode)) {
                        Label(L10n.t("native.files.menu.view.\(mode.rawValue)"), systemImage: mode.symbol)
                    }
                    .keyboardShortcut(KeyEquivalent(mode.shortcut), modifiers: .command)
                }

                Divider()

                Menu(L10n.t("native.files.menu.groupBy")) {
                    ForEach(FilesGrouping.allCases) { grouping in
                        Toggle(isOn: groupingBinding(grouping)) {
                            Text(L10n.t(grouping.titleKey))
                        }
                    }
                }

                Divider()

                Toggle(isOn: hiddenFilesBinding) {
                    Label(L10n.t("native.files.showHidden"), systemImage: "eye")
                }
                .keyboardShortcut(".", modifiers: [.command, .shift])

                Button(L10n.t("native.files.menu.customizeToolbar")) {
                    model?.isCustomizingToolbar = true
                }
            }
            .disabled(model == nil)
        }

        CommandMenu(L10n.t("native.files.menu.go")) {
            Group {
                Button(L10n.t("native.files.back")) { model?.goBack() }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(model?.backStack.isEmpty != false)
                Button(L10n.t("native.files.forward")) { model?.goForward() }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(model?.forwardStack.isEmpty != false)
                Button(L10n.t("native.files.menu.up")) { model?.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                    .disabled(model?.path.isEmpty != false)

                Divider()

                Section(L10n.t("native.files.favorites")) {
                    ForEach(model?.favorites ?? [], id: \.self) { favorite in
                        Button(favoriteTitle(favorite)) { model?.openFavorite(favorite) }
                    }
                }
            }
            .disabled(model == nil)
        }
    }

    private var hiddenFilesBinding: Binding<Bool> {
        Binding(
            get: { model?.showsHidden ?? false },
            set: { model?.showsHidden = $0 }
        )
    }

    private func viewModeBinding(_ mode: FilesViewMode) -> Binding<Bool> {
        Binding(
            get: { model?.viewMode == mode },
            set: { if $0 { model?.viewMode = mode } }
        )
    }

    private func groupingBinding(_ grouping: FilesGrouping) -> Binding<Bool> {
        Binding(
            get: { model?.grouping == grouping },
            set: { if $0 { model?.grouping = grouping } }
        )
    }

    private func favoriteTitle(_ path: String) -> String {
        guard let name = path.split(separator: "/").last else {
            return L10n.t("native.files.menu.serverFolder")
        }
        return String(name)
    }
}
