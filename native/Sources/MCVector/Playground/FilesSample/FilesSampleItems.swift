// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AppKit
    import GlassKit
    import SwiftUI

    /// The pieces every toolbar candidate is built from, so the candidates
    /// differ only in which pieces they place and where.
    @MainActor
    struct FilesSampleItems {
        @Bindable var state: PlaygroundFilesState
        var searchFocus: FocusState<Bool>.Binding
        @Binding var isSearchExpanded: Bool
        @Binding var isHoverSearchShown: Bool
        @Binding var isFindBarShown: Bool

        var hasSelection: Bool { state.selection != .none }
        private var single: Bool { state.selection == .one || state.selection == .zip }
        private var busy: Bool { state.selection == .busy }

        // MARK: Navigation

        /// ‹ › ⌃, and the folder name as a menu for the Title Menu candidate.
        var navigation: some View {
            HStack(spacing: 8) {
                navigationButtons
                if state.path == .titleMenu, state.toolbar != .inline { FilesSampleTitleMenu(state: state) }
            }
        }

        /// ‹ › only, as Finder.
        var backForward: some View {
            ControlGroup {
                button(playgroundText("戻る", "Back"), "chevron.left") { state.folder.removeLast() }
                    .disabled(state.folder.isEmpty)
                button(playgroundText("進む", "Forward"), "chevron.right") {}
                    .disabled(true)
            }
            .controlGroupStyle(.navigation)
        }

        /// The four views, folded into one menu when the window is narrow (Finder).
        @ViewBuilder var viewSwitchOrMenu: some View {
            if state.windowWidth >= 980 {
                viewSwitch
            } else {
                Menu {
                    Picker(playgroundText("表示", "View"), selection: $state.viewMode) {
                        ForEach(Self.viewModes, id: \.id) { mode in
                            Label(playgroundText(mode.ja, mode.en), systemImage: mode.symbol).tag(mode.id)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Label(
                        playgroundText("表示", "View"),
                        systemImage: Self.viewModes.first { $0.id == state.viewMode }?.symbol ?? "list.bullet")
                }
                .help(playgroundText("表示", "View"))
            }
        }

        /// Search for the Finder-style candidates: a magnifier that widens into a
        /// field; only this item animates.
        var expandingSearch: some View {
            let expanded = isSearchExpanded || !state.query.isEmpty
            return Group {
                if expanded {
                    FilesSampleSearchField(text: $state.query, prompt: searchPrompt, focus: searchFocus)
                        .frame(width: 200)
                        .onAppear { searchFocus.wrappedValue = true }
                        .onChange(of: searchFocus.wrappedValue) { _, focused in
                            if !focused, state.query.isEmpty { isSearchExpanded = false }
                        }
                        .transition(.glassBlur.combined(with: .opacity))
                } else {
                    button(searchPrompt, "magnifyingglass") { isSearchExpanded = true }
                        .transition(.glassBlur.combined(with: .opacity))
                }
            }
            .animation(Motion.snappy, value: expanded)
        }

        private var navigationButtons: some View {
            ControlGroup {
                button(playgroundText("戻る", "Back"), "chevron.left") { state.folder.removeLast() }
                    .disabled(state.folder.isEmpty)
                button(playgroundText("進む", "Forward"), "chevron.right") {}
                    .disabled(true)
            }
            .controlGroupStyle(.navigation)
        }

        // MARK: View

        /// A view or grouping choice: its id, its names and Finder's symbol.
        struct Choice {
            let id: String
            let ja: String
            let en: String
            var symbol = ""
        }

        static let viewModes = [
            Choice(id: "icons", ja: "アイコン", en: "Icons", symbol: "square.grid.2x2"),
            Choice(id: "list", ja: "リスト", en: "List", symbol: "list.bullet"),
            Choice(id: "columns", ja: "カラム", en: "Columns", symbol: "rectangle.split.3x1"),
            Choice(id: "gallery", ja: "ギャラリー", en: "Gallery", symbol: "squares.below.rectangle"),
        ]
        static let groupings = [
            Choice(id: "none", ja: "なし", en: "None"), Choice(id: "kind", ja: "種類", en: "Kind"),
            Choice(id: "date", ja: "更新日", en: "Date Modified"), Choice(id: "size", ja: "サイズ", en: "Size"),
        ]

        var viewSwitch: some View {
            Picker(playgroundText("表示", "View"), selection: $state.viewMode) {
                ForEach(Self.viewModes, id: \.id) { mode in
                    Label(playgroundText(mode.ja, mode.en), systemImage: mode.symbol).tag(mode.id)
                }
            }
            .pickerStyle(.segmented)
            .labelStyle(.iconOnly)
            .labelsHidden()
            .help(playgroundText("表示", "View"))
        }

        private var groupingPicker: some View {
            Picker(playgroundText("グループ", "Group"), selection: $state.grouping) {
                ForEach(Self.groupings, id: \.id) { Text(playgroundText($0.ja, $0.en)).tag($0.id) }
            }
        }

        var groupMenu: some View {
            Menu {
                groupingPicker.pickerStyle(.inline)
            } label: {
                Label(playgroundText("グループ", "Group"), systemImage: "square.grid.3x1.below.line.grid.1x2")
            }
            .help(playgroundText("グループ", "Group"))
        }

        /// View, grouping and hidden files in one menu (the compact candidate).
        var viewMenu: some View {
            Menu {
                Picker(playgroundText("表示", "View"), selection: $state.viewMode) {
                    ForEach(Self.viewModes, id: \.id) { mode in
                        Label(playgroundText(mode.ja, mode.en), systemImage: mode.symbol).tag(mode.id)
                    }
                }
                .pickerStyle(.inline)
                Menu(playgroundText("グループ", "Group")) { groupingPicker.pickerStyle(.inline) }
                Divider()
                Toggle(playgroundText("隠しファイルを表示", "Show Hidden Files"), isOn: $state.showsHidden)
            } label: {
                Label(
                    playgroundText("表示", "View"),
                    systemImage: Self.viewModes.first { $0.id == state.viewMode }?.symbol ?? "list.bullet")
            }
            .help(playgroundText("表示", "View"))
        }

        // MARK: Actions

        var newMenu: some View {
            Menu {
                Button(playgroundText("新しいフォルダ", "New Folder"), systemImage: "folder.badge.plus") {}
                Button(playgroundText("新しいファイル", "New File"), systemImage: "doc.badge.plus") {}
                Divider()
                Button(playgroundText("ファイルを読み込む…", "Import Files…"), systemImage: "square.and.arrow.down") {}
            } label: {
                Label(playgroundText("新規", "New"), systemImage: "plus")
            }
            .help(playgroundText("新規", "New"))
        }

        var actionMenu: some View {
            Menu {
                Button(playgroundText("開く", "Open"), systemImage: "arrow.up.right.square") {}.disabled(!single)
                Button(playgroundText("クイックルック", "Quick Look"), systemImage: "eye") {}.disabled(!hasSelection)
                Button(playgroundText("情報を見る", "Get Info"), systemImage: "info.circle") {}.disabled(!single)
                Divider()
                Button(playgroundText("名前を変更", "Rename"), systemImage: "pencil") {}.disabled(!single || busy)
                Button(playgroundText("複製", "Duplicate"), systemImage: "plus.square.on.square") {}
                    .disabled(!hasSelection || busy)
                Button(playgroundText("移動…", "Move…"), systemImage: FilesToolbarCatalog.moveSymbol) {}
                    .disabled(!hasSelection || busy)
                Divider()
                Button(playgroundText("圧縮", "Compress"), systemImage: "doc.zipper") {}.disabled(!hasSelection || busy)
                Button(playgroundText("解凍", "Extract"), systemImage: "arrow.up.bin") {}
                    .disabled(state.selection != .zip)
                Divider()
                Button(playgroundText("パスをコピー", "Copy Path"), systemImage: "doc.on.doc") {}.disabled(!hasSelection)
            } label: {
                Label(playgroundText("操作", "Action"), systemImage: "ellipsis.circle")
            }
            .help(playgroundText("操作", "Action"))
        }

        var trash: some View {
            button(playgroundText("ゴミ箱に入れる", "Move to Trash"), "trash") {}
                .disabled(!hasSelection || busy)
        }

        var rename: some View {
            button(playgroundText("名前を変更", "Rename"), "pencil") {}.disabled(!single || busy)
        }
        var duplicate: some View {
            button(playgroundText("複製", "Duplicate"), "plus.square.on.square") {}.disabled(!hasSelection || busy)
        }
        var move: some View {
            button(playgroundText("移動…", "Move…"), FilesToolbarCatalog.moveSymbol) {}.disabled(!hasSelection || busy)
        }
        var compress: some View {
            button(playgroundText("圧縮", "Compress"), "doc.zipper") {}.disabled(!hasSelection || busy)
        }

        var openInFinder: some View {
            Button {
            } label: {
                Label {
                    Text(playgroundText("Finder で開く", "Open in Finder"))
                } icon: {
                    finderIcon
                }
            }
            .help(playgroundText("Finder で開く", "Open in Finder"))
        }

        @ViewBuilder private var finderIcon: some View {
            switch state.finderIcon {
            case .real:
                Image(nsImage: NSWorkspace.shared.icon(forFile: "/System/Library/CoreServices/Finder.app"))
                    .resizable()
                    .frame(width: 18, height: 18)
            case .arrow: Image(systemName: "arrow.up.forward.app")
            case .folder: Image(systemName: "folder")
            }
        }

        var serverActions: some View {
            ControlGroup {
                button(playgroundText("起動", "Start"), "play.fill") {}
                button(playgroundText("再起動", "Restart"), "arrow.clockwise") {}.disabled(true)
                button(playgroundText("停止", "Stop"), "stop.fill") {}.disabled(true)
                button(playgroundText("サーバー設定", "Server Settings"), "gearshape") {}
            }
        }

        // MARK: Search

        var searchPrompt: String { playgroundText("検索", "Search") }

        @ViewBuilder var search: some View {
            switch state.search {
            case .fixed:
                FilesSampleSearchField(text: $state.query, prompt: searchPrompt, focus: searchFocus)
                    .frame(width: 200)
            case .hover:
                button(searchPrompt, "magnifyingglass") { isHoverSearchShown = true }
                    .onHover { if $0 { isHoverSearchShown = true } }
                    .popover(isPresented: $isHoverSearchShown, arrowEdge: .bottom) {
                        FilesSampleSearchField(text: $state.query, prompt: searchPrompt, focus: searchFocus)
                            .frame(width: 240)
                            .padding(10)
                            .onAppear { searchFocus.wrappedValue = true }
                    }
            case .expand:
                if isSearchExpanded || !state.query.isEmpty {
                    FilesSampleSearchField(text: $state.query, prompt: searchPrompt, focus: searchFocus)
                        .frame(width: 200)
                        .onAppear { searchFocus.wrappedValue = true }
                        .onChange(of: searchFocus.wrappedValue) { _, focused in
                            if !focused, state.query.isEmpty { isSearchExpanded = false }
                        }
                } else {
                    button(searchPrompt, "magnifyingglass") { isSearchExpanded = true }
                }
            case .findBar:
                button(searchPrompt, "magnifyingglass") { isFindBarShown.toggle() }
            }
        }

        /// ⌘F for each search candidate.
        func focusSearch() {
            switch state.search {
            case .fixed: searchFocus.wrappedValue = true
            case .hover: isHoverSearchShown = true
            case .expand: isSearchExpanded = true
            case .findBar: isFindBarShown = true
            }
        }

        private func button(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
            Button(title, systemImage: symbol, action: action).help(title)
        }
    }

    /// A plain rounded field for the toolbar; not `.searchable`, whose AppKit
    /// item crashes the toolbar customization sheet.
    struct FilesSampleSearchField: View {
        @Binding var text: String
        let prompt: String
        var focus: FocusState<Bool>.Binding

        var body: some View {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(prompt, text: $text)
                    .textFieldStyle(.plain)
                    .focused(focus)
                if !text.isEmpty {
                    Button(playgroundText("消す", "Clear"), systemImage: "xmark.circle.fill") { text = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.quaternary.opacity(0.6), in: Capsule())
        }
    }
#endif
