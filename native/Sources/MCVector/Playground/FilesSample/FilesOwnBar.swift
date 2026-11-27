// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// The "Own" toolbar host: the whole Files bar drawn by GlassKit inside the
    /// window's toolbar row, so the glass motion is ours. Right-click opens its
    /// customization; while customizing, buttons are dragged on the bar itself.
    struct FilesOwnBar: View {
        @Bindable var state: PlaygroundFilesState
        let layout: ToolbarLayout
        @Binding var isEditing: Bool
        @Binding var selected: Set<String>
        @State private var isSearchExpanded = false
        @FocusState private var searchFocused: Bool

        var body: some View {
            GlassLiquidBar(
                groups: (isEditing ? layout.editingGroups : layout.groups).map { $0.map(slot) },
                universe: ToolbarLayout.allItems + layout.spaces,
                height: 30
            )
            .environment(\.glassBarEditing, isEditing ? editing : nil)
            .environment(\.glassMeltStyle, state.ownMelt.style)
            .contextMenu {
                Button(playgroundText("ツールバーをカスタマイズ…", "Customize Toolbar…")) { isEditing = true }
            }
        }

        private var editing: GlassBarEditing {
            GlassBarEditing(
                selected: selected,
                toggleSelection: { id in
                    if ToolbarLayout.isSpace(id) { return }
                    if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
                },
                drop: { dragged, target, placement in
                    let place: ToolbarLayout.Placement =
                        switch placement {
                        case .before: .before
                        case .onto: .onto
                        case .after: .after
                        }
                    layout.drop(dragged, on: target, place)
                })
        }

        private func slot(_ id: String) -> GlassBarSlot {
            if ToolbarLayout.isSpace(id) {
                return GlassBarSlot(id: id, width: 26, help: playgroundText("スペース", "Space")) { Color.clear }
            }
            if id == "search" { return searchSlot }
            let item = FilesBarCatalog.item(id)
            return GlassBarSlot(
                id: id, width: 34, help: item.title, isEnabled: isEnabled(id),
                action: { action(id) },
                label: { FilesBarCatalog.icon(id).font(.system(size: 14, weight: .medium)) })
        }

        /// Search stands apart: a magnifier that widens into a field (Finder).
        private var searchSlot: GlassBarSlot {
            let expanded = isSearchExpanded || !state.query.isEmpty
            return GlassBarSlot(
                id: "search", width: expanded ? 200 : 34, help: playgroundText("検索", "Search"),
                action: { isSearchExpanded = true },
                label: { searchLabel(expanded: expanded) })
        }

        private func searchLabel(expanded: Bool) -> some View {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .medium))
                if expanded {
                    TextField(playgroundText("検索", "Search"), text: $state.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onAppear { searchFocused = true }
                        .onChange(of: searchFocused) { _, focused in
                            if !focused, state.query.isEmpty { isSearchExpanded = false }
                        }
                }
            }
            .padding(.horizontal, expanded ? 10 : 0)
        }

        private func isEnabled(_ id: String) -> Bool {
            let selection = state.selection
            switch id {
            case "back", "up": return !state.folder.isEmpty
            case "forward": return false
            case "rename", "info": return selection == .one || selection == .zip
            case "duplicate", "move", "compress", "trash", "quicklook", "copyPath":
                return selection != .none && selection != .busy
            default: return true
            }
        }

        private func action(_ id: String) {
            switch id {
            case "back", "up": if !state.folder.isEmpty { state.folder.removeLast() }
            case "icons", "list", "columns", "gallery": state.viewMode = id
            case "hidden": state.showsHidden.toggle()
            default: break
            }
        }
    }

    /// Names and symbols of the Files bar's buttons.
    enum FilesBarCatalog {
        struct Item {
            let symbol: String
            let title: String
        }

        private struct Entry {
            let symbol: String
            let japanese: String
            let english: String

            init(_ symbol: String, _ japanese: String, _ english: String) {
                self.symbol = symbol
                self.japanese = japanese
                self.english = english
            }
        }

        private static let table: [String: Entry] = [
            "back": Entry("chevron.left", "戻る", "Back"),
            "forward": Entry("chevron.right", "進む", "Forward"),
            "up": Entry("chevron.up", "上の階層へ", "Enclosing Folder"),
            "icons": Entry("square.grid.2x2", "アイコン", "Icons"),
            "list": Entry("list.bullet", "リスト", "List"),
            "columns": Entry("rectangle.split.3x1", "カラム", "Columns"),
            "gallery": Entry("squares.below.rectangle", "ギャラリー", "Gallery"),
            "group": Entry("square.grid.3x1.below.line.grid.1x2", "グループ", "Group"),
            "new": Entry("plus", "新規", "New"),
            "rename": Entry("pencil", "名前を変更", "Rename"),
            "duplicate": Entry("plus.square.on.square", "複製", "Duplicate"),
            "move": Entry("arrow.forward.folder", "移動", "Move"),
            "compress": Entry("doc.zipper", "圧縮", "Compress"),
            "trash": Entry("trash", "ゴミ箱に入れる", "Move to Trash"),
            "finder": Entry("macwindow", "Finder で開く", "Open in Finder"),
            "search": Entry("magnifyingglass", "検索", "Search"),
            "quicklook": Entry("eye", "クイックルック", "Quick Look"),
            "info": Entry("info.circle", "情報を見る", "Get Info"),
            "copyPath": Entry("doc.on.doc", "パスをコピー", "Copy Path"),
            "hidden": Entry("eye.slash", "隠しファイル", "Hidden Files"),
        ]

        static func item(_ id: String) -> Item {
            guard let entry = table[id] else { return Item(symbol: "questionmark", title: id) }
            return Item(symbol: entry.symbol, title: playgroundText(entry.japanese, entry.english))
        }

        /// The real Finder icon for "Open in Finder"; a symbol for the rest.
        @ViewBuilder
        static func icon(_ id: String) -> some View {
            if id == "finder" {
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"))
                    .resizable()
                    .frame(width: 17, height: 17)
            } else {
                Image(systemName: item(id).symbol)
            }
        }
    }
#endif
