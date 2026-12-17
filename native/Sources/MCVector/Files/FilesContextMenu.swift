// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// The right-click menu: every toolbar action, each with its symbol. On the
/// empty area it offers what applies to the folder itself.
struct FilesContextMenu: View {
    let model: FilesModel
    let names: Set<String>

    var body: some View {
        if names.isEmpty {
            folderMenu
        } else {
            entryMenu
        }
    }

    @ViewBuilder
    private var folderMenu: some View {
        Button(L10n.t("native.files.newFolder"), systemImage: "folder.badge.plus") {
            Task { await model.create(isDirectory: true) }
        }
        Button(L10n.t("native.files.newFile"), systemImage: "doc.badge.plus") {
            Task { await model.create(isDirectory: false) }
        }
        Button(L10n.t("native.files.importFiles"), systemImage: "square.and.arrow.down") {
            model.importWithPanel()
        }
        Divider()
        Button(L10n.t("native.files.paste"), systemImage: "doc.on.clipboard") {
            Task { await model.paste(move: false) }
        }
        .disabled(!model.canPaste || model.isBusy)
        Button(L10n.t("native.files.pasteMove"), systemImage: FilesToolbarCatalog.moveSymbol) {
            Task { await model.paste(move: true) }
        }
        .disabled(!model.canPaste || model.isBusy)
        Divider()
        Button(L10n.t("files.contextMenu.move"), systemImage: FilesToolbarCatalog.moveSymbol) {
            model.requestMoveCurrentFolder()
        }
        .disabled(model.path.isEmpty)
        Button(
            L10n.t(model.isFavorite ? "native.files.removeFavorite" : "native.files.addFavorite"),
            systemImage: model.isFavorite ? "star.slash" : "star"
        ) {
            model.toggleFavorite()
        }
        Divider()
        Button(L10n.t("native.files.openInFinder"), systemImage: "folder") { model.showInFinder() }
        Button(L10n.t("native.files.copyPath"), systemImage: "link") { model.copyPaths([]) }
        Divider()
        Toggle(isOn: Bindable(model).showsHidden) {
            Label(L10n.t("native.files.showHidden"), systemImage: "eye")
        }
        Button(L10n.t("native.files.refresh"), systemImage: "arrow.clockwise") {
            Task { await model.reload() }
        }
    }

    @ViewBuilder
    private var entryMenu: some View {
        let single = Self.single(names)
        if let single {
            Button(L10n.t("native.files.open"), systemImage: "arrow.up.forward.app") { model.open(single) }
            if Self.isFile(single, in: model.items) {
                openWithMenu(single)
            }
        }
        Button(L10n.t("native.files.quickLook"), systemImage: "eye") {
            model.selection = names
            FilesQuickLook.shared.toggle(model)
        }
        if let single {
            Button(L10n.t("native.files.getInfo"), systemImage: "info.circle") {
                model.selection = [single]
                model.infoTarget = single
            }
            Divider()
            Button(L10n.t("files.contextMenu.rename"), systemImage: "pencil") {
                Task { await model.rename(single) }
            }
        }
        Button(L10n.t("native.files.duplicate"), systemImage: "plus.square.on.square") {
            Task { await model.duplicate(names) }
        }
        .disabled(model.isBusy)
        Button(L10n.t("files.contextMenu.moveItem"), systemImage: FilesToolbarCatalog.moveSymbol) {
            model.requestMove(names)
        }
        Button(L10n.t("files.contextMenu.compressItem"), systemImage: "doc.zipper") {
            Task { await model.compress(names) }
        }
        .disabled(model.isBusy)
        if Self.canExtract(names) {
            Button(L10n.t("files.contextMenu.extractItem"), systemImage: "arrow.up.bin") {
                Task { await model.extract(names) }
            }
            .disabled(model.isBusy)
        }
        Button(L10n.t("native.files.toolbarNewFolderWithSelection"), systemImage: "folder.badge.plus") {
            Task { await model.newFolderWithSelection(names) }
        }
        .disabled(model.isBusy)
        if let single, FilesModel.canValidate(single) {
            Button(L10n.t("native.files.toolbarValidate"), systemImage: "checkmark.seal") {
                Task { await model.checkFormat(single) }
            }
        }
        Divider()
        Button(L10n.t("native.files.toolbarCopy"), systemImage: "doc.on.doc") { model.copyItems(names) }
        ShareLink(items: model.fileURLs(names)) {
            Label(L10n.t("native.files.toolbarShare"), systemImage: "square.and.arrow.up")
        }
        Divider()
        Button(L10n.t("native.files.revealInFinder"), systemImage: "folder") {
            model.showInFinder(Self.revealTarget(names))
        }
        Button(L10n.t("native.files.copyPath"), systemImage: "link") { model.copyPaths(names) }
        if let single, Self.isFolder(single, in: model.items) {
            let relative = model.relative(single)
            Button(
                L10n.t(model.favorites.contains(relative) ? "native.files.removeFavorite" : "native.files.addFavorite"),
                systemImage: model.favorites.contains(relative) ? "star.slash" : "star"
            ) {
                model.toggleFavorite(relative)
            }
        }
        Divider()
        Button(L10n.t("native.files.moveToTrash"), systemImage: "trash", role: .destructive) {
            Task { await model.trash(names) }
        }
    }

    /// Right-clicking a selected entry acts on the whole selection; any other
    /// entry, on that entry alone (as Finder does).
    nonisolated static func names(for clicked: String, selection: Set<String>) -> Set<String> {
        selection.contains(clicked) ? selection : [clicked]
    }

    /// The one entry the menu is for, or nil for several.
    nonisolated static func single(_ names: Set<String>) -> String? {
        names.count == 1 ? names.first : nil
    }

    /// Open With is for files; Add to Favorites for folders. An entry not in
    /// the listing is neither.
    nonisolated static func isFile(_ name: String, in items: [FileRow]) -> Bool {
        items.first { $0.name == name }?.isDirectory == false
    }

    nonisolated static func isFolder(_ name: String, in items: [FileRow]) -> Bool {
        items.first { $0.name == name }?.isDirectory == true
    }

    /// Extract only when every chosen entry is a zip.
    nonisolated static func canExtract(_ names: Set<String>) -> Bool {
        !names.isEmpty && names.allSatisfy(FileKind.isZip)
    }

    /// Reveal in Finder shows the one entry, or the first by name of several.
    nonisolated static func revealTarget(_ names: Set<String>) -> String {
        single(names) ?? names.sorted()[0]
    }

    /// "Open With": the default app, the other apps by name, then Other….
    private func openWithMenu(_ name: String) -> some View {
        let apps = model.openWithApps(for: name)
        return Menu {
            ForEach(apps.filter(\.isDefault)) { app in appButton(app, name: name) }
            if apps.contains(where: \.isDefault) { Divider() }
            ForEach(apps.filter { !$0.isDefault }) { app in appButton(app, name: name) }
            if !apps.isEmpty { Divider() }
            Button(L10n.t("native.files.openWithOther")) { model.openWithOtherApp(name) }
        } label: {
            Label(L10n.t("native.files.openWith"), systemImage: "arrow.up.right.square")
        }
    }

    private func appButton(_ app: OpenWithApp, name: String) -> some View {
        Button {
            model.open(name, with: app.url)
        } label: {
            Label {
                Text(app.isDefault ? L10n.t("native.files.openWithDefault", ["app": app.name]) : app.name)
            } icon: {
                Image(nsImage: app.icon)
            }
        }
    }
}
