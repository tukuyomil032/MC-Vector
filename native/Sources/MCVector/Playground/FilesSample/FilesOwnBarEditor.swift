// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// Customize Toolbar… for the "Own" host, laid out like the system's sheet.
    /// The bar above stays live: drag buttons on it to reorder, drop one onto
    /// another to join its group, ⌘-click several and choose Make Group.
    struct FilesOwnBarEditor: View {
        let layout: ToolbarLayout
        @Binding var selected: Set<String>
        let done: () -> Void

        var body: some View {
            VStack(alignment: .leading, spacing: 16) {
                Text(playgroundText("よく使う項目をツールバーにドラッグしてください…", "Drag your favorite items into the toolbar…"))
                    .font(.headline)
                palette
                grouping
                Divider()
                Text(playgroundText("…または、デフォルトセットをツールバーにドラッグしてください。", "…or drag the default set into the toolbar."))
                    .foregroundStyle(.secondary)
                defaultSet
                HStack {
                    Spacer()
                    Button(playgroundText("完了", "Done"), action: done)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
            .frame(width: 640)
        }

        /// Buttons not on the bar, and Space. Dropping a bar button here removes it.
        private var palette: some View {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(96)), count: 6), spacing: 14) {
                ForEach(layout.available, id: \.self) { id in
                    chip(FilesBarCatalog.item(id).title) { FilesBarCatalog.icon(id) }
                        .draggable(id)
                }
                chip(playgroundText("スペース", "Space")) {
                    Circle().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: [3]))
                        .frame(width: 18, height: 18)
                }
                .draggable(ToolbarLayout.spaceToken)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
            .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .dropDestination(for: String.self) { ids, _ in
                guard let id = ids.first, id != ToolbarLayout.spaceToken, id != ToolbarLayout.defaultSetToken else {
                    return false
                }
                layout.remove(id)
                selected.remove(id)
                return true
            }
        }

        /// The three ways to make a group, side by side for comparison.
        private var grouping: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(playgroundText("グループの作り方", "Making groups")).font(.subheadline.weight(.semibold))
                Label(
                    playgroundText("区切りを抜く：スペースをバーから外すと、となり同士がつながる", "Remove a space: neighbors melt together"),
                    systemImage: "1.circle")
                Label(
                    playgroundText(
                        "重ねてまとめる：ボタンを別のボタンの真ん中に落とすと、そのグループに入る",
                        "Stack: drop a button on the middle of another to join its group"),
                    systemImage: "2.circle")
                HStack {
                    Label(
                        playgroundText(
                            "選んでまとめる：⌘ クリックで選んで（\(selected.count) 個）", "Select: ⌘-click (\(selected.count))"),
                        systemImage: "3.circle")
                    Button(playgroundText("グループにする", "Make Group")) {
                        layout.group(selected)
                        selected = []
                    }
                    .disabled(selected.count < 2)
                    Button(playgroundText("選択を外す", "Deselect")) { selected = [] }
                        .disabled(selected.isEmpty)
                }
            }
            .font(.callout)
        }

        private var defaultSet: some View {
            HStack {
                HStack(spacing: 2) {
                    ForEach(ToolbarLayout.defaults, id: \.self) { token in
                        if ToolbarLayout.isSpace(token) {
                            Spacer().frame(width: 8)
                        } else {
                            FilesBarCatalog.icon(token).frame(width: 22)
                        }
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.4), in: Capsule())
                .draggable(ToolbarLayout.defaultSetToken)
                Spacer()
                Button(playgroundText("デフォルトに戻す", "Restore Defaults")) {
                    layout.reset()
                    selected = []
                }
                .disabled(layout.isDefault)
            }
        }

        private func chip(_ title: String, @ViewBuilder icon: () -> some View) -> some View {
            VStack(spacing: 6) {
                icon()
                    .frame(width: 34, height: 34)
                    .glassSurface(Circle())
                Text(title).font(.caption).lineLimit(1)
            }
        }
    }
#endif
