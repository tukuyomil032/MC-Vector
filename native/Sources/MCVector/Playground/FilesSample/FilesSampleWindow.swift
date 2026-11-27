// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// A Files view stand-in in its own window, so the toolbar candidates are
    /// real window toolbars: right-click › Customize Toolbar…, tooltips, and »
    /// when the window is narrow all behave as they would in the app.
    struct FilesSampleWindow: View {
        static let windowID = "playground.files"

        @Bindable private var state = PlaygroundFilesState.shared
        @FocusState private var searchFocused: Bool
        @State private var isSearchExpanded = false
        @State private var isHoverSearchShown = false
        @State private var isFindBarShown = false

        private var items: FilesSampleItems {
            FilesSampleItems(
                state: state, searchFocus: $searchFocused, isSearchExpanded: $isSearchExpanded,
                isHoverSearchShown: $isHoverSearchShown, isFindBarShown: $isFindBarShown)
        }

        private var folderName: String { state.folder.last ?? "test" }

        var body: some View {
            toolbar(
                VStack(spacing: 0) {
                    if state.toolbar == .inline { FilesSampleInlineBar(items: items, state: state) }
                    if state.path == .crumbs, state.toolbar != .inline {
                        FilesSampleCrumbs(state: state).padding(.horizontal, 14).frame(height: 34)
                        Divider()
                    }
                    if isFindBarShown, state.search == .findBar { findBar }
                    FilesSampleList(state: state)
                    if state.path == .pathBar { FilesSamplePathBar(state: state) }
                    FilesSampleControls(state: state)
                }
            )
            // The title menu draws the folder name itself.
            .navigationTitle(state.path == .titleMenu ? "" : folderName)
            .navigationSubtitle(state.path == .titleMenu ? "" : "test")
            .background { shortcuts }
            .preferredColorScheme(state.isDark ? .dark : .light)
            .frame(minWidth: 640, minHeight: 520)
            .animation(Motion.snappy, value: isFindBarShown)
            .onChange(of: state.search) {
                isSearchExpanded = false
                isHoverSearchShown = false
                isFindBarShown = false
            }
        }

        /// Each candidate is its own customizable toolbar (its own id), which also
        /// tries switching toolbars at run time the way the views of the app will.
        @ViewBuilder
        private func toolbar(_ content: some View) -> some View {
            // A second, plain `.toolbar` would make the window toolbar stop being
            // customizable, so the title menu rides in the navigation item.
            let titled = content
            switch state.toolbar {
            case .own:
                ownHost(titled)
            case .standard:
                standardHost(titled)
            case .finder:
                titled.toolbar(id: "playground.files.finder") {
                    finderItems
                    ToolbarItem(id: "search") { items.search }
                }
            case .finderPlus:
                titled.toolbar(id: "playground.files.finderPlus") {
                    finderItems
                    ToolbarItem(id: "server") { items.serverActions }
                    ToolbarItem(id: "search") { items.search }
                }
            case .compact:
                titled.toolbar(id: "playground.files.compact") {
                    ToolbarItem(id: "nav", placement: .navigation) { items.navigation }
                    ToolbarItem(id: "view") { items.viewMenu }
                    ToolbarItem(id: "new") { items.newMenu }
                    ToolbarItem(id: "action") { items.actionMenu }
                    ToolbarItem(id: "trash") { items.trash }
                    ToolbarItem(id: "finder") { items.openInFinder }
                    ToolbarItem(id: "search") { items.search }
                }
            case .allButtons:
                titled.toolbar(id: "playground.files.allButtons") {
                    ToolbarItem(id: "nav", placement: .navigation) { items.navigation }
                    ToolbarItem(id: "view") { items.viewSwitch }
                    ToolbarItem(id: "group") { items.groupMenu }
                    ToolbarItem(id: "new") { items.newMenu }
                    selectionButtons
                    ToolbarItem(id: "finder") { items.openInFinder }
                    ToolbarItem(id: "search") { items.search }
                }
            case .inline:
                // No customizable toolbar here, so a plain one can hold the title menu.
                titled.toolbar {
                    if state.path == .titleMenu {
                        ToolbarItem(placement: .navigation) { FilesSampleTitleMenu(state: state) }
                    }
                }
            }
        }

        // MARK: Standard host

        /// ToolbarSpacer needs macOS 26; before it, the groups simply touch.
        @ViewBuilder
        private func standardHost(_ content: some View) -> some View {
            if #available(macOS 26, *) {
                content.toolbar(id: "playground.files.standard") { standardItems }
            } else {
                content.toolbar(id: "playground.files.standard15") {
                    ToolbarItem(id: "nav", placement: .navigation) { items.navigation }
                    ToolbarItem(id: "view") { items.viewSwitch }
                    ToolbarItem(id: "search") { items.search }
                }
            }
        }

        /// The default layout with a space between groups, so macOS draws each
        /// group as its own glass and the customization sheet offers spaces.
        @available(macOS 26, *)
        @ToolbarContentBuilder
        private var standardItems: some CustomizableToolbarContent {
            ToolbarItem(id: "nav", placement: .navigation) { items.navigation }
            ToolbarItem(id: "view") { items.viewSwitch }
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "group") { items.groupMenu }
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "new") { items.newMenu }
            ToolbarSpacer(.fixed)
            selectionButtons
            standardTail
        }

        @available(macOS 26, *)
        @ToolbarContentBuilder
        private var standardTail: some CustomizableToolbarContent {
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "finder") { items.openInFinder }
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "search") { items.search }
        }

        // MARK: Own host

        @State private var ownLayout = ToolbarLayout(key: "playground.files.ownBar")
        @State private var isCustomizingOwn = false
        @State private var ownSelection: Set<String> = []

        /// GlassKit's bar in the toolbar row, without the system's glass behind it.
        @ViewBuilder
        private func ownHost(_ content: some View) -> some View {
            let bar = FilesOwnBar(
                state: state, layout: ownLayout, isEditing: $isCustomizingOwn, selected: $ownSelection)
            Group {
                if #available(macOS 26, *) {
                    content.toolbar {
                        ToolbarItem(placement: .navigation) { bar }.sharedBackgroundVisibility(.hidden)
                    }
                } else {
                    content.toolbar { ToolbarItem(placement: .navigation) { bar } }
                }
            }
            .toolbar(removing: .title)
            .onChange(of: state.ownCustomizeRequest) { isCustomizingOwn = true }
            .sheet(
                isPresented: $isCustomizingOwn, onDismiss: { ownSelection = [] },
                content: {
                    FilesOwnBarEditor(layout: ownLayout, selected: $ownSelection) { isCustomizingOwn = false }
                })
        }

        /// The Finder candidates' items up to the search field.
        @ToolbarContentBuilder
        private var finderItems: some CustomizableToolbarContent {
            ToolbarItem(id: "nav", placement: .navigation) { items.navigation }
            ToolbarItem(id: "view") { items.viewSwitch }
            ToolbarItem(id: "group") { items.groupMenu }
            ToolbarItem(id: "new") { items.newMenu }
            ToolbarItem(id: "action") { items.actionMenu }
            ToolbarItem(id: "trash") { items.trash }
            ToolbarItem(id: "finder") { items.openInFinder }
        }

        /// A toolbar block holds at most ten items, so these come as one block.
        @ToolbarContentBuilder
        private var selectionButtons: some CustomizableToolbarContent {
            ToolbarItem(id: "rename") { items.rename }
            ToolbarItem(id: "duplicate") { items.duplicate }
            ToolbarItem(id: "move") { items.move }
            ToolbarItem(id: "compress") { items.compress }
            ToolbarItem(id: "trash") { items.trash }
        }

        private var findBar: some View {
            HStack(spacing: 10) {
                FilesSampleSearchField(text: $state.query, prompt: items.searchPrompt, focus: $searchFocused)
                    .onAppear { searchFocused = true }
                Button(playgroundText("完了", "Done")) {
                    state.query = ""
                    isFindBarShown = false
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.bar)
            .overlay(alignment: .bottom) { Divider() }
            .transition(.move(edge: .top).combined(with: .opacity))
        }

        private var shortcuts: some View {
            Button("") { items.focusSearch() }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
#endif
