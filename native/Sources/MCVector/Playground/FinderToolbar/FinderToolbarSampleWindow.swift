// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Files view's own toolbar laid out like macOS 26 Finder, built two
    /// ways to compare: macOS's own toolbar (Standard) and GlassKit's bars
    /// (Own). Each has a toolbar of its own, so neither shares a saved
    /// customization with any other window. Parts come from the Files sample
    /// (FilesSampleItems, FilesSampleList, FilesSamplePathBar).
    struct FinderToolbarSampleWindow: View {
        static let windowID = "playground.finderToolbar"

        @Bindable private var state = PlaygroundFilesState.shared
        @FocusState private var searchFocused: Bool
        @State private var isSearchExpanded = false
        @State private var isHoverSearchShown = false
        @State private var isFindBarShown = false
        @State private var ownLayout = ToolbarLayout(
            key: "playground.finderToolbar.own", defaults: ToolbarLayout.finderDefaults,
            allItems: ToolbarLayout.finderItems)
        @State private var isCustomizingOwn = false

        private var items: FilesSampleItems {
            FilesSampleItems(
                state: state, searchFocus: $searchFocused, isSearchExpanded: $isSearchExpanded,
                isHoverSearchShown: $isHoverSearchShown, isFindBarShown: $isFindBarShown)
        }

        var body: some View {
            host(
                VStack(spacing: 0) {
                    FilesSampleList(state: state)
                    FilesSamplePathBar(state: state)
                    FinderToolbarControls(state: state)
                }
                // Not a sheet, so the toolbar stays live while it is open.
                .toolbarEditorPopover(isPresented: ownEditorShown) {
                    FilesToolbarEditor(layout: ownLayout) { isCustomizingOwn = false }
                }
            )
            // The toolbars fold and overflow by the window's width, as Finder does.
            .onGeometryChange(for: CGFloat.self) {
                $0.size.width
            } action: {
                state.windowWidth = $0
            }
            .preferredColorScheme(state.isDark ? .dark : .light)
            // A right-click in the toolbar row only ever opens AppKit's own
            // menu, so the Own bars' editor is offered there, as Finder does.
            .background {
                if state.finderHost == .own {
                    ToolbarCustomizeMenuHost(title: playgroundText("ツールバーをカスタマイズ…", "Customize Toolbar…")) {
                        isCustomizingOwn = true
                    }
                }
            }
            .frame(minWidth: 560, minHeight: 480)
            .onChange(of: state.finderHost) {
                isSearchExpanded = false
                isCustomizingOwn = false
            }
            .onChange(of: state.ownCustomizeRequest) { isCustomizingOwn = true }
            .onChange(of: isCustomizingOwn) { _, customizing in
                if GlassDebug.sink != nil {
                    GlassDebug.log("finderToolbar.customizing", customizing ? "opened" : "closed")
                }
            }
            .onChange(of: ownLayout.tokens) { _, tokens in
                guard GlassDebug.sink != nil else { return }
                GlassDebug.log("finderToolbar.tokens", "\(tokens)")
            }
        }

        /// Like Finder there is no title here: the path bar names the folder.
        @ViewBuilder
        private func host(_ content: some View) -> some View {
            switch state.finderHost {
            case .standard: standardHost(content).toolbar(removing: .title)
            case .own: ownHost(content).toolbar(removing: .title)
            }
        }

        // MARK: Standard

        /// macOS's own toolbar: ‹ › on the left, a flexible space, the rest on
        /// the right, search fixed at the right end. Its own id, so its
        /// customization is saved apart from every other toolbar.
        @ViewBuilder
        private func standardHost(_ content: some View) -> some View {
            if #available(macOS 26, *) {
                content.toolbar(id: "playground.finderToolbar.standard") { standardItems }
            } else {
                content.toolbar(id: "playground.finderToolbar.standard15") {
                    ToolbarItem(id: "nav", placement: .navigation) { items.backForward }
                    ToolbarItem(id: "view") { items.viewSwitchOrMenu }
                    ToolbarItem(id: "search") { items.expandingSearch }
                }
            }
        }

        /// Finder's default set: a space between groups, so macOS draws each
        /// group as its own glass; removing a space joins two groups into one.
        @available(macOS 26, *)
        @ToolbarContentBuilder
        private var standardItems: some CustomizableToolbarContent {
            ToolbarItem(id: "nav", placement: .navigation) { items.backForward }
            ToolbarSpacer(.flexible)
            ToolbarItem(id: "view") { items.viewSwitchOrMenu }
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "group") { items.groupMenu }
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "new") { items.newMenu }
            ToolbarSpacer(.fixed)
            standardActions
            standardTail
        }

        @available(macOS 26, *)
        @ToolbarContentBuilder
        private var standardActions: some CustomizableToolbarContent {
            ToolbarItem(id: "rename") { items.rename }
            ToolbarItem(id: "duplicate") { items.duplicate }
            ToolbarItem(id: "move") { items.move }
            ToolbarItem(id: "compress") { items.compress }
            ToolbarItem(id: "trash") { items.trash }
        }

        @available(macOS 26, *)
        @ToolbarContentBuilder
        private var standardTail: some CustomizableToolbarContent {
            ToolbarSpacer(.fixed)
            ToolbarItem(id: "finder") { items.openInFinder }
            // Always the last item: it cannot be moved or removed.
            ToolbarItem(id: "search") { items.expandingSearch }.customizationBehavior(.disabled)
            ToolbarItem(id: "action") { items.actionMenu }.defaultCustomization(.hidden)
        }

        // MARK: Own

        /// GlassKit's bars in the toolbar row, without the system's glass behind
        /// them: the left side, a flexible space, the right side with search.
        /// A plain toolbar (not customizable by macOS): right-click opens the
        /// bars' own editor instead.
        @ViewBuilder
        private func ownHost(_ content: some View) -> some View {
            let left = ownBar(.left)
            let right = ownBar(.right)
            if #available(macOS 26, *) {
                content.toolbar {
                    ToolbarItem(placement: .navigation) { left }.sharedBackgroundVisibility(.hidden)
                    ToolbarSpacer(.flexible)
                    ToolbarItem(placement: .primaryAction) { right }.sharedBackgroundVisibility(.hidden)
                }
            } else {
                content.toolbar {
                    ToolbarItem(placement: .navigation) { left }
                    ToolbarItem(placement: .primaryAction) { right }
                }
            }
        }

        private func ownBar(_ side: FinderOwnBar.Side) -> FinderOwnBar {
            FinderOwnBar(
                side: side, state: state, layout: ownLayout, isEditing: $isCustomizingOwn,
                isSearchExpanded: $isSearchExpanded)
        }

        /// The Own bars' editor is open (only for the Own host).
        private var ownEditorShown: Binding<Bool> {
            Binding(
                get: { state.finderHost == .own && isCustomizingOwn },
                set: { isCustomizingOwn = $0 })
        }
    }

    /// The switches under the sample: the host, the selection, dark.
    struct FinderToolbarControls: View {
        @Bindable var state: PlaygroundFilesState

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                VariantPicker(label: playgroundText("作り方", "Host"), selection: $state.finderHost) { $0.summary }
                HStack(spacing: 12) {
                    Text(playgroundText("選択", "Selection"))
                        .font(.callout.weight(.semibold))
                        .frame(width: 96, alignment: .leading)
                    Picker(playgroundText("選択", "Selection"), selection: $state.selection) {
                        ForEach(PlaygroundState.Selection.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    Toggle(playgroundText("ダーク", "Dark"), isOn: $state.isDark).toggleStyle(.checkbox)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.thinMaterial)
            .overlay(alignment: .top) { Divider() }
        }
    }
#endif
