// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// The Files toolbar's menu and popover buttons, and its » menu.
extension FilesToolbar {
    func menuLabel(_ symbol: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).font(.system(size: 16))
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
        }
    }

    func groupSlot(width: CGFloat) -> GlassBarSlot {
        GlassBarSlot(
            id: "group", width: width, help: L10n.t("native.files.groupBy"), isEnabled: model.viewMode != .columns,
            menu: {
                Picker(L10n.t("native.files.groupBy"), selection: $model.grouping) {
                    ForEach(FilesGrouping.allCases) { Text(L10n.t($0.titleKey)).tag($0) }
                }
                .pickerStyle(.inline)
            },
            label: { menuLabel(FilesToolbarCatalog.symbol("group")) })
    }

    func newSlot(width: CGFloat) -> GlassBarSlot {
        GlassBarSlot(
            id: "new", width: width, help: L10n.t("native.files.new"),
            popover: GlassBarPopover(isPresented: $model.isShowingNew) {
                FilesNewPopover(model: model) { model.isShowingNew = false }
            },
            label: { menuLabel(FilesToolbarCatalog.symbol("new")) })
    }

    /// The four views folded into one menu when the window is narrow.
    func viewMenuSlot(width: CGFloat) -> GlassBarSlot {
        GlassBarSlot(
            id: "viewMenu", width: width, help: L10n.t("native.files.menu.view"),
            menu: {
                Picker(L10n.t("native.files.menu.view"), selection: $model.viewMode) {
                    ForEach(FilesViewMode.allCases) { mode in
                        Label(L10n.t(mode.titleKey), systemImage: mode.symbol).tag(mode)
                    }
                }
                .pickerStyle(.inline)
            },
            label: { menuLabel(model.viewMode.symbol) })
    }

    /// The star: marks this folder, and lists the marked folders to jump to.
    func favoritesSlot(width: CGFloat) -> GlassBarSlot {
        GlassBarSlot(
            id: "favorites", width: width, help: L10n.t("native.files.favorites"),
            menu: {
                Button(
                    L10n.t(model.isFavorite ? "native.files.removeFavorite" : "native.files.addFavorite"),
                    systemImage: model.isFavorite ? "star.slash" : "star"
                ) {
                    model.toggleFavorite()
                }
                if !model.favorites.isEmpty {
                    Section(L10n.t("native.files.favorites")) {
                        ForEach(model.favorites, id: \.self) { favorite in
                            Button(favorite.isEmpty ? serverName : favorite, systemImage: "folder") {
                                model.openFavorite(favorite)
                            }
                        }
                    }
                }
            },
            label: {
                Image(systemName: model.isFavorite ? "star.fill" : "star")
                    .font(.system(size: 16))
                    .foregroundStyle(model.isFavorite ? AnyShapeStyle(Color.yellow) : AnyShapeStyle(.primary))
            })
    }

    /// Share: the macOS share picker, opened under this button.
    func shareSlot(width: CGFloat) -> GlassBarSlot {
        let model = model
        let selection = selection
        let requests = shareRequests
        return GlassBarSlot(
            id: "share", width: width, help: FilesToolbarCatalog.title("share"), isEnabled: canActOnSelection,
            action: { shareRequests += 1 },
            label: {
                FilesToolbarCatalog.icon("share")
                    .font(.system(size: 16))
                    .background {
                        SharePickerAnchor(trigger: requests) { model.fileURLs(selection) }
                    }
            })
    }

    /// The buttons that did not fit, then the server's actions.
    @ViewBuilder var overflowMenu: some View {
        let overflow = fitting.overflow.filter { !ToolbarLayout.isSpace($0) }
        ForEach(overflow, id: \.self) { id in
            Button(FilesToolbarCatalog.title(id), systemImage: FilesToolbarCatalog.symbol(id)) { act(id) }
                .disabled(!isEnabled(id))
        }
        if !overflow.isEmpty { Divider() }
        FilesServerActions(serverID: model.serverID)
    }
}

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
            .disabled(!ServerStatusStyle.canStart(status) || runtime.javaDownload?.serverID == serverID)
            Button(L10n.t("server.actions.restart"), systemImage: "arrow.clockwise") {
                Task { await runtime.restart(serverID) }
            }
            .disabled(status != "online")
            Button(L10n.t("server.actions.stop"), systemImage: "stop.fill") {
                Task { await runtime.stop(serverID) }
            }
            .disabled(status != "online")
            Button(L10n.t("nav.settings"), systemImage: "gearshape") { app.openServerSettings() }
        }
    }
}
