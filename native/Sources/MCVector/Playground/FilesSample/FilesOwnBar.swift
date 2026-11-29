// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// The "Own" toolbar host: the whole Files bar drawn by GlassKit inside the
    /// window's toolbar row, so the glass motion is ours. Right-click opens its
    /// customization; while customizing, buttons are dragged on the bar itself.
    /// (The Finder-style version is FinderOwnBar, in its own sample window.)
    struct FilesOwnBar: View {
        @Bindable var state: PlaygroundFilesState
        let layout: ToolbarLayout
        @Binding var isEditing: Bool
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
        }

        private var editing: GlassBarEditing {
            let layout = layout
            return GlassBarEditing(hover: { layout.hover = $0 }, drop: { layout.drop($0) })
        }

        private func slot(_ id: String) -> GlassBarSlot {
            if ToolbarLayout.isSpace(id) {
                return .spacer(
                    id: id, width: 26, help: playgroundText("スペース", "Space"),
                    isDropTarget: !id.hasPrefix(ToolbarLayout.newSpacePrefix))
            }
            if id == "search" { return searchSlot }
            return GlassBarSlot(
                id: id, width: 34, help: FilesToolbarCatalog.title(id), isEnabled: isEnabled(id),
                action: { action(id) },
                label: { FilesToolbarCatalog.icon(id).font(.system(size: 14, weight: .medium)) })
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
            .glassBlurPulse(expanded)
        }

        private func isEnabled(_ id: String) -> Bool {
            let selection = state.selection
            switch id {
            case "back": return !state.folder.isEmpty
            case "forward": return false
            case "rename", "info": return selection == .one || selection == .zip
            case "duplicate", "move", "compress", "trash", "quicklook", "copyPath":
                return selection != .none && selection != .busy
            default: return true
            }
        }

        private func action(_ id: String) {
            switch id {
            case "back": if !state.folder.isEmpty { state.folder.removeLast() }
            case "icons", "list", "columns", "gallery": state.viewMode = id
            case "hidden": state.showsHidden.toggle()
            default: break
            }
        }
    }
#endif
