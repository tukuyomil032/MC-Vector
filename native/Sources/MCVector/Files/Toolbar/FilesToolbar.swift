// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import MCVectorCore
import SwiftUI

/// The Files toolbar, laid out like macOS 26 Finder (the Playground's
/// FinderOwnBar): the left side of the flexible space (‹ ›) and the right
/// side (views, menus, actions, search at the end) are two GlassKit liquid
/// bars in the window's toolbar row, at Finder's sizes, with » after search. As the window
/// narrows, the four views fold into one menu, then the last groups move
/// into ». The server's actions (▶ ↻ ■ ⚙) live at the bottom of », so the
/// row reads like Finder's. Its layout is the user's (ToolbarLayout.files);
/// right-click or View › Customize Toolbar… opens the editor, and while it
/// is open the buttons are dragged on the bars themselves.
struct FilesToolbar: View {
    enum Side { case left, right }

    let side: Side
    @Bindable var model: FilesModel
    let layout: ToolbarLayout
    /// Names the server's root folder among the favorites.
    let serverName: String
    /// The window's width: the right side folds by it.
    let windowWidth: CGFloat
    @Binding var isSearchExpanded: Bool
    @FocusState private var searchFocused: Bool
    /// Bumped by Share; the picker opens under the button.
    @State var shareRequests = 0

    static let viewModes = FilesViewMode.allCases.map(\.rawValue)
    static let searchFieldWidth: CGFloat = 200

    var body: some View {
        GlassLiquidBar(groups: groups, universe: universe, height: GlassTuning.toolbarHeight)
            .environment(\.glassBarEditing, isEditing ? editing : nil)
            .environment(\.glassMeltStyle, .system)
            // ⌘F (and the Find menu) widen the search into a field.
            .onChange(of: model.isFiltering) { _, filtering in
                if filtering, side == .right { openSearch() }
            }
    }

    private var isEditing: Bool { model.isCustomizingToolbar }

    private var universe: [String] {
        layout.allItems + ["viewMenu", "overflow", "search"] + layout.spaces
    }

    private var editing: GlassBarEditing {
        layout.glassEditing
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
        return Self.ordered(fitting.groups).map { $0.map(slot) }
    }

    /// The fitted groups as the bar shows them: search, then » at the very
    /// end, so the server's actions in » sit right of search.
    static func ordered(_ fitted: [[String]]) -> [[String]] {
        fitted.filter { $0 != ["overflow"] } + [["search"], ["overflow"]]
    }

    /// The right side as it fits: all of it, then the views folded into one
    /// menu, then groups from the end moved into » (as Finder does). » is
    /// always there: the server's actions are in it.
    var fitting: (groups: [[String]], overflow: [String]) {
        Self.fit(right: tokens, left: layout.sides.left, windowWidth: windowWidth, searchExpanded: isSearchExpanded)
    }

    /// `right`'s groups as they fit beside `left` and search in a window this
    /// wide, with » last; what did not fit goes into ».
    static func fit(right: [String], left: [String], windowWidth: CGFloat, searchExpanded: Bool)
        -> (groups: [[String]], overflow: [String])
    {
        var groups = ToolbarLayout.groups(of: right)
        let room = windowWidth - reservedWidth(left: left, searchExpanded: searchExpanded)
        let folded = groups.map { group in
            group.contains("icons") ? group.filter { !viewModes.contains($0) } + ["viewMenu"] : group
        }
        if width(of: groups + [["overflow"]]) <= room { return (groups + [["overflow"]], []) }
        groups = folded
        var overflow: [String] = []
        while !groups.isEmpty, width(of: groups + [["overflow"]]) > room {
            overflow.insert(contentsOf: groups.removeLast(), at: 0)
        }
        return (groups + [["overflow"]], overflow)
    }

    /// The toolbar's gaps and edges and its smallest flexible space, as
    /// macOS reserves them (measured in the Playground by narrowing the
    /// window in 20 pt steps).
    static let toolbarChrome: CGFloat = 112

    /// Everything in the toolbar row but the right side's buttons.
    static func reservedWidth(left: [String], searchExpanded: Bool) -> CGFloat {
        let leftWidth = width(of: ToolbarLayout.groups(of: left))
        let search = searchExpanded ? searchFieldWidth : GlassTuning.toolbarHeight
        return toolbarChrome + leftWidth + GlassTuning.groupGap + search
    }

    /// Groups' width as the bar lays them out: their buttons, the padding of
    /// groups of several, and a gap between groups.
    static func width(of groups: [[String]]) -> CGFloat {
        let pieces = groups.map { group in
            group.reduce(0) { $0 + slotWidth($1, alone: group.count == 1) }
                + (group.count > 1 ? GlassTuning.groupPadding * 2 : 0)
        }
        return pieces.reduce(0, +) + GlassTuning.groupGap * CGFloat(max(groups.count - 1, 0))
    }

    static func slotWidth(_ id: String, alone: Bool) -> CGFloat {
        switch id {
        case "group", "new", "viewMenu": GlassTuning.toolbarMenuWidth
        case ToolbarLayout.flexToken: 64
        default: alone ? GlassTuning.toolbarHeight : GlassTuning.toolbarButtonWidth
        }
    }

    /// Whether the button at `index` is alone between spaces (a round piece).
    private func isAlone(_ index: Int) -> Bool { Self.isAlone(index, in: tokens) }

    static func isAlone(_ index: Int, in tokens: [String]) -> Bool {
        let before = index == 0 || ToolbarLayout.isSpace(tokens[index - 1])
        let after = index == tokens.count - 1 || ToolbarLayout.isSpace(tokens[index + 1])
        return before && after
    }

    // MARK: Slots

    var selection: Set<String> { model.selection }
    private var single: String? { selection.count == 1 ? selection.first : nil }
    var canActOnSelection: Bool { !selection.isEmpty && !model.isBusy }
    private var onlyZips: Bool { !selection.isEmpty && selection.allSatisfy(FileKind.isZip) }

    private func slot(_ id: String) -> GlassBarSlot {
        if ToolbarLayout.isSpace(id) || id == ToolbarLayout.flexToken {
            let isFlex = id == ToolbarLayout.flexToken
            return .spacer(
                id: id, width: isFlex ? 64 : GlassTuning.spaceWidth,
                help: L10n.t(isFlex ? "native.files.toolbarFlexibleSpace" : "native.files.toolbarSpace"),
                isDropTarget: !id.hasPrefix(ToolbarLayout.newSpacePrefix))
        }
        let alone = isEditing || tokens.firstIndex(of: id).map { isAlone($0) } ?? true
        let width = Self.slotWidth(id, alone: alone)
        switch id {
        case "search": return searchSlot
        case "group": return groupSlot(width: width)
        case "new": return newSlot(width: width)
        case "viewMenu": return viewMenuSlot(width: width)
        case "favorites": return favoritesSlot(width: width)
        case "share": return shareSlot(width: width)
        case "overflow":
            return GlassBarSlot(
                id: id, width: GlassTuning.toolbarHeight, help: "»", menu: { overflowMenu },
                label: { Image(systemName: "chevron.right.2").font(.system(size: 15, weight: .medium)) })
        case "compress" where onlyZips:
            let selection = selection
            return button(
                id, width: width, symbol: "arrow.up.bin", title: L10n.t("files.toolbar.extract"),
                enabled: !model.isBusy, action: { Task { await model.extract(selection) } })
        default:
            return button(id, width: width, enabled: isEnabled(id), action: { act(id) })
        }
    }

    private func button(
        _ id: String, width: CGFloat, symbol: String? = nil, title: String? = nil, enabled: Bool,
        action: @escaping () -> Void
    ) -> GlassBarSlot {
        let current = FilesViewMode(rawValue: id) == model.viewMode
        return GlassBarSlot(
            id: id, width: width, help: title ?? FilesToolbarCatalog.title(id), isEnabled: enabled, action: action,
            label: {
                Group {
                    if let symbol {
                        Image(systemName: symbol)
                    } else {
                        FilesToolbarCatalog.icon(id)
                    }
                }
                .font(.system(size: 16, weight: current ? .semibold : .regular))
                .foregroundStyle(current ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            })
    }

    func isEnabled(_ id: String) -> Bool {
        switch id {
        case "back": !model.backStack.isEmpty
        case "forward": !model.forwardStack.isEmpty
        case "rename": single != nil && !model.isBusy
        case "duplicate", "move", "compress", "trash", "copyPath", "copy", "newFolderWithSelection":
            canActOnSelection
        case "quicklook", "info": !selection.isEmpty
        case "selectAll": !model.visibleRows.isEmpty
        case "paste": model.canPaste && !model.isBusy
        case "validate": single.map(FilesModel.canValidate) ?? false
        default: true
        }
    }

    func act(_ id: String) {
        if let mode = FilesViewMode(rawValue: id) {
            model.viewMode = mode
        } else {
            actions[id]?()
        }
    }

    /// What each plain button does, by its id.
    private var actions: [String: () -> Void] {
        let model = model
        let selection = selection
        let single = single
        return [
            "back": model.goBack,
            "forward": model.goForward,
            "rename": { if let single { Task { await model.rename(single) } } },
            "duplicate": { Task { await model.duplicate(selection) } },
            "move": { model.requestMove(selection) },
            "compress": { Task { await model.compress(selection) } },
            "trash": { Task { await model.trash(selection) } },
            "finder": { model.showInFinder() },
            "selectAll": model.toggleSelectAll,
            "quicklook": { FilesQuickLook.shared.toggle(model) },
            "info": model.showInfo,
            "copyPath": { model.copyPaths(selection) },
            "hidden": { model.showsHidden.toggle() },
            "reload": { Task { await model.reload() } },
            "copy": { model.copyItems(selection) },
            "paste": { Task { await model.paste(move: false) } },
            "newFolderWithSelection": { Task { await model.newFolderWithSelection(selection) } },
            "undo": { if model.undoManager.canUndo { model.undoManager.undo() } },
            "validate": { if let single { Task { await model.checkFormat(single) } } },
        ]
    }

    // MARK: Search

    /// Search stays at the right end: a magnifier that widens into a field.
    /// It filters the current folder by name (FilesModel.filter); Esc clears
    /// and closes it. The glass flows wider and its contents blur through.
    private var searchSlot: GlassBarSlot {
        // While customizing, it stays the magnifier so it can be dragged.
        let expanded = (isSearchExpanded || !model.filter.isEmpty) && !isEditing
        return GlassBarSlot(
            id: "search", width: expanded ? Self.searchFieldWidth : GlassTuning.toolbarHeight,
            help: L10n.t("native.files.filter"),
            action: openSearch,
            label: { searchLabel(expanded: expanded) })
    }

    private func searchLabel(expanded: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 16))
            if expanded {
                TextField(L10n.t("native.files.filter"), text: $model.filter)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand { closeSearch() }
                    .onChange(of: searchFocused) { _, focused in
                        if !focused, model.filter.isEmpty { closeSearch() }
                    }
                    .transition(.glassBlur.combined(with: .opacity))
            }
        }
        .padding(.horizontal, expanded ? 12 : 0)
        .frame(maxWidth: .infinity, alignment: expanded ? .leading : .center)
        // The magnifier blurs into the field (and back) as the glass widens.
        .glassBlurPulse(expanded)
    }

    /// The field takes focus once the glass has widened.
    private func openSearch() {
        isSearchExpanded = true
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            searchFocused = true
        }
    }

    private func closeSearch() {
        model.filter = ""
        model.isFiltering = false
        isSearchExpanded = false
        searchFocused = false
    }
}
