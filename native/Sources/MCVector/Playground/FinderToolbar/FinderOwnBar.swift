// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// The "Own" toolbar host, laid out like macOS 26 Finder: the left side
    /// (‹ ›) and the right side (views, menus, actions, Open in Finder) of the
    /// flexible space each sit in the window's toolbar row, with search fixed at
    /// the right end. Sizes are Finder's (GlassTuning.toolbar*). When the window
    /// narrows, the four views fold into one menu, then the last buttons move
    /// into a » menu. Right-click opens the customization; while customizing,
    /// buttons are dragged on the bars themselves.
    struct FinderOwnBar: View {
        enum Side { case left, right }

        let side: Side
        @Bindable var state: PlaygroundFilesState
        let layout: ToolbarLayout
        @Binding var isEditing: Bool
        @Binding var isSearchExpanded: Bool
        @FocusState private var searchFocused: Bool

        private static let viewModes = ["icons", "list", "columns", "gallery"]
        private static let searchFieldWidth: CGFloat = 200

        var body: some View {
            GlassLiquidBar(groups: groups, universe: universe, height: GlassTuning.toolbarHeight)
                .environment(\.glassBarEditing, isEditing ? editing : nil)
                .environment(\.glassMeltStyle, .system)
        }

        private var universe: [String] {
            layout.allItems + ["viewMenu", "overflow", "search"] + layout.spaces
        }

        // MARK: Layout

        private var tokens: [String] { side == .left ? layout.sides.left : layout.sides.right }

        private var groups: [[GlassBarSlot]] {
            if isEditing {
                var groups = ToolbarLayout.editingGroups(of: tokens)
                // The flexible space shows while customizing, so it can be moved or removed.
                if side == .left, layout.shownTokens.contains(ToolbarLayout.flexToken) {
                    groups.append([ToolbarLayout.flexToken])
                }
                if side == .right { groups.append(["search"]) }
                return groups.map { $0.map(slot) }
            }
            guard side == .right else { return ToolbarLayout.groups(of: tokens).map { $0.map(slot) } }
            return fitting.groups.map { $0.map(slot) } + [[searchSlot]]
        }

        /// The right side as it fits: all of it, then the views folded into one
        /// menu, then groups from the end moved into » (as Finder does).
        private var fitting: (groups: [[String]], overflow: [String]) {
            var groups = ToolbarLayout.groups(of: tokens)
            let room = state.windowWidth - reservedWidth
            let folded = groups.map { group in
                group.contains("icons") ? group.filter { !Self.viewModes.contains($0) } + ["viewMenu"] : group
            }
            GlassDebug.log(
                "finderOwnBar.fit",
                "window=\(state.windowWidth) reserved=\(reservedWidth) room=\(room) "
                    + "full=\(width(of: groups)) folded=\(width(of: folded)) groups=\(groups)")
            if width(of: groups) <= room { return (groups, []) }
            groups = folded
            if width(of: groups) <= room { return (groups, []) }
            var overflow: [String] = []
            while !groups.isEmpty, width(of: groups + [["overflow"]]) > room {
                overflow.insert(contentsOf: groups.removeLast(), at: 0)
            }
            return (groups + [["overflow"]], overflow)
        }

        /// The traffic lights, the toolbar's gaps and edges and its smallest
        /// flexible space, as macOS reserves them. Measured by narrowing the
        /// window in 20 pt steps (as a hand would): with the 84 pt left side, a
        /// 564 pt right item showed at 760 pt and went into macOS's own » at
        /// 750 pt, so 187–196 pt beside the item; 196 − 84 = 112.
        private static let toolbarChrome: CGFloat = 112

        /// Everything in the toolbar row but the right side's buttons.
        private var reservedWidth: CGFloat {
            let left = width(of: ToolbarLayout.groups(of: layout.sides.left))
            let search = isSearchExpanded ? Self.searchFieldWidth : GlassTuning.toolbarHeight
            return Self.toolbarChrome + left + GlassTuning.groupGap + search
        }

        private func width(of groups: [[String]]) -> CGFloat {
            let pieces = groups.map { group in
                group.reduce(0) { $0 + slotWidth($1, alone: group.count == 1) } + (group.count > 1 ? 8 : 0)
            }
            return pieces.reduce(0, +) + GlassTuning.groupGap * CGFloat(max(groups.count - 1, 0))
        }

        private func slotWidth(_ id: String, alone: Bool) -> CGFloat {
            switch id {
            case "group", "new", "viewMenu": GlassTuning.toolbarMenuWidth
            case ToolbarLayout.flexToken: 64
            default: alone ? GlassTuning.toolbarHeight : GlassTuning.toolbarButtonWidth
            }
        }

        // MARK: Slots

        private func slot(_ id: String) -> GlassBarSlot {
            let alone = !isEditing && tokens.firstIndex(of: id).map { isAlone($0) } ?? true
            let width = slotWidth(id, alone: alone)
            if ToolbarLayout.isSpace(id) || id == ToolbarLayout.flexToken {
                let title =
                    id == ToolbarLayout.flexToken
                    ? playgroundText("フレキシブルスペース", "Flexible Space") : playgroundText("スペース", "Space")
                return .spacer(
                    id: id, width: id == ToolbarLayout.flexToken ? 64 : GlassTuning.spaceWidth, help: title,
                    isDropTarget: !id.hasPrefix(ToolbarLayout.newSpacePrefix))
            }
            switch id {
            case "group": return menuSlot(id, width: width) { groupMenu }
            case "new": return menuSlot(id, width: width) { newMenu }
            case "viewMenu": return menuSlot(id, width: width, symbol: currentViewSymbol) { viewMenu }
            case "overflow":
                return GlassBarSlot(
                    id: id, width: GlassTuning.toolbarHeight, help: "»", menu: { overflowMenu },
                    label: { Image(systemName: "chevron.right.2").font(.system(size: 15, weight: .medium)) })
            case "search": return searchSlot
            default:
                let current = id == state.viewMode
                return GlassBarSlot(
                    id: id, width: width, help: FilesToolbarCatalog.title(id), isEnabled: isEnabled(id),
                    action: { action(id) },
                    label: {
                        FilesToolbarCatalog.icon(id)
                            .font(.system(size: 16, weight: current ? .semibold : .regular))
                            .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                    })
            }
        }

        /// Whether the button at `index` is alone between spaces (a round piece).
        private func isAlone(_ index: Int) -> Bool {
            let before = index == 0 || ToolbarLayout.isSpace(tokens[index - 1])
            let after = index == tokens.count - 1 || ToolbarLayout.isSpace(tokens[index + 1])
            return before && after
        }

        private func menuSlot(
            _ id: String, width: CGFloat, symbol: String? = nil, @ViewBuilder menu: () -> some View
        ) -> GlassBarSlot {
            GlassBarSlot(id: id, width: width, help: FilesToolbarCatalog.title(id), menu: menu) {
                HStack(spacing: 3) {
                    Image(systemName: symbol ?? FilesToolbarCatalog.symbol(id)).font(.system(size: 16))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
            }
        }

        /// Search stays at the right end: a magnifier that widens into a field.
        /// Only this piece changes; the glass flows wider and its contents blur
        /// through the change.
        private var searchSlot: GlassBarSlot {
            let expanded = (isSearchExpanded || !state.query.isEmpty) && !isEditing
            return GlassBarSlot(
                id: "search", width: expanded ? Self.searchFieldWidth : GlassTuning.toolbarHeight,
                help: playgroundText("検索", "Search"),
                action: {
                    isSearchExpanded = true
                    Task {
                        try? await Task.sleep(for: .milliseconds(60))
                        searchFocused = true
                    }
                },
                label: { searchLabel(expanded: expanded) })
        }

        private func searchLabel(expanded: Bool) -> some View {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 16))
                if expanded {
                    TextField(playgroundText("検索", "Search"), text: $state.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onExitCommand {
                            state.query = ""
                            isSearchExpanded = false
                        }
                        .onChange(of: searchFocused) { _, focused in
                            if !focused, state.query.isEmpty { isSearchExpanded = false }
                        }
                        .transition(.glassBlur.combined(with: .opacity))
                }
            }
            .padding(.horizontal, expanded ? 12 : 0)
            .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
            // The magnifier blurs into the field (and back) as the glass widens.
            .glassBlurPulse(expanded)
        }

        // MARK: Menus

        private var currentViewSymbol: String {
            FilesToolbarCatalog.symbol(state.viewMode)
        }

        private var viewMenu: some View {
            Picker(playgroundText("表示", "View"), selection: $state.viewMode) {
                ForEach(Self.viewModes, id: \.self) { mode in
                    Label(FilesToolbarCatalog.title(mode), systemImage: FilesToolbarCatalog.symbol(mode)).tag(mode)
                }
            }
            .pickerStyle(.inline)
        }

        private var groupMenu: some View {
            Picker(playgroundText("グループ", "Group"), selection: $state.grouping) {
                ForEach(FilesSampleItems.groupings, id: \.id) { Text(playgroundText($0.ja, $0.en)).tag($0.id) }
            }
            .pickerStyle(.inline)
        }

        @ViewBuilder private var newMenu: some View {
            Button(playgroundText("新しいフォルダ", "New Folder"), systemImage: "folder.badge.plus") {}
            Button(playgroundText("新しいファイル", "New File"), systemImage: "doc.badge.plus") {}
            Divider()
            Button(playgroundText("ファイルを読み込む…", "Import Files…"), systemImage: "square.and.arrow.down") {}
        }

        @ViewBuilder private var overflowMenu: some View {
            ForEach(fitting.overflow, id: \.self) { id in
                Button(FilesToolbarCatalog.title(id), systemImage: FilesToolbarCatalog.symbol(id)) { action(id) }
                    .disabled(!isEnabled(id))
            }
        }

        // MARK: Editing and actions

        private var editing: GlassBarEditing {
            GlassBarEditing(hover: { layout.hover = $0 }, drop: { layout.drop($0) })
        }

        private func isEnabled(_ id: String) -> Bool {
            let selection = state.selection
            switch id {
            case "back": return !state.folder.isEmpty
            case "forward": return false
            case "rename", "info": return selection == .one || selection == .zip
            case "duplicate", "move", "compress", "trash", "quicklook", "copyPath", "copy", "share",
                "newFolderWithSelection":
                return selection != .none && selection != .busy
            case "validate": return selection == .one
            default: return true
            }
        }

        private func action(_ id: String) {
            switch id {
            case "back": if !state.folder.isEmpty { state.folder.removeLast() }
            case "icons", "list", "columns", "gallery": state.viewMode = id
            case "hidden": state.showsHidden.toggle()
            // The sample has no files: the new actions only say they ran.
            default: GlassDebug.log("finderToolbar.action", "id=\(id)")
            }
        }
    }
#endif
