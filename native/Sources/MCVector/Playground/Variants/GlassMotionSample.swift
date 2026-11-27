// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// GlassKit's own glass motion next to Apple's: hold a button and drag it,
    /// switch the screen to see the glass flow into a new shape, and add or
    /// remove a gap to see a group tear apart and melt back.
    struct GlassMotionSample: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            VStack(alignment: .leading, spacing: 22) {
                VariantPicker(label: playgroundText("動き", "Motion"), selection: $state.press) { $0.summary }
                VariantPicker(label: playgroundText("くっつき", "Melting"), selection: $state.melt) { $0.summary }
                Button(playgroundText("自動で動かす", "Autoplay"), systemImage: "play.fill") { state.autoplayRun += 1 }
                    .glassButtonStyle(prominent: true)
                if state.press == .shader, !GlassShadersStatus.isAvailable {
                    Text(playgroundText("GlassKit.metallib が無いから、シェーダーは効いてへん", "GlassKit.metallib is missing"))
                        .foregroundStyle(.orange)
                }

                demo(
                    playgroundText("iOS の見本（動画と同じ並び）", "iOS sample (as in the recording)"),
                    switchTitle: state.isSearchScreen
                        ? playgroundText("戻る", "Back") : playgroundText("検索へ", "To Search")
                ) {
                    state.isSearchScreen.toggle()
                } bar: {
                    GlassLiquidBar(
                        groups: state.isSearchScreen ? searchGroups : homeGroups,
                        universe: ["opt", "back", "field", "plus", "cast", "search"]
                    )
                    .environment(\.glassScriptedPress, state.iosPress)
                }

                demo(
                    playgroundText("ファイル画面の既定の並び", "Files default layout"),
                    switchTitle: state.isEditorScreen
                        ? playgroundText("一覧へ", "To List") : playgroundText("エディタへ", "To Editor")
                ) {
                    state.isEditorScreen.toggle()
                } bar: {
                    GlassLiquidBar(groups: filesGroups, universe: Self.filesUniverse)
                        .environment(\.glassScriptedPress, state.filesPress)
                }
                Toggle(playgroundText("ゴミ箱の前に区切りを入れる", "Gap before Trash"), isOn: $state.splitsTrash)
                    .toggleStyle(.switch)
            }
            .environment(\.glassPressStyle, state.press.style)
            .environment(\.glassMeltStyle, state.melt.style)
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                for _ in 0..<state.autoplayRepeats where !Task.isCancelled {
                    await GlassMotionAutoplay(state: state).run()
                }
            }
        }

        private func demo(
            _ title: String, switchTitle: String, toggle: @escaping () -> Void, @ViewBuilder bar: () -> some View
        ) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(title).font(.headline)
                    Button(switchTitle, action: toggle).glassButtonStyle()
                }
                bar()
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }

        // MARK: iOS sample

        private var homeGroups: [[GlassBarSlot]] {
            [
                [pill("opt", "P 0pt", width: 74)],
                [pill("plus", "C 0 +", width: 74)],
                [icon("cast", "airplayvideo"), icon("search", "magnifyingglass") { state.isSearchScreen = true }],
            ]
        }

        private var searchGroups: [[GlassBarSlot]] {
            [
                [icon("back", "chevron.left") { state.isSearchScreen = false }],
                [
                    GlassBarSlot(id: "field", width: 240, help: playgroundText("検索", "Search")) {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                            Text(playgroundText("作品名・人名で検索", "Search titles or people"))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                    }
                ],
            ]
        }

        // MARK: Files layout

        private static let filesUniverse = [
            "back", "forward", "up", "close", "icons", "list", "columns", "gallery", "group", "new", "save",
            "format", "rename", "duplicate", "move", "compress", "trash", "finder", "search",
        ]

        private var filesGroups: [[GlassBarSlot]] {
            if state.isEditorScreen {
                return [
                    [icon("close", "chevron.left") { state.isEditorScreen = false }],
                    [icon("save", "square.and.arrow.down"), icon("format", "text.alignleft")],
                    [icon("search", "magnifyingglass")],
                ]
            }
            let edit = [
                icon("rename", "pencil"), icon("duplicate", "plus.square.on.square"),
                icon("move", "arrow.forward.folder"), icon("compress", "doc.zipper"),
            ]
            let trash = icon("trash", "trash")
            var groups = [
                [icon("back", "chevron.left"), icon("forward", "chevron.right"), icon("up", "chevron.up")],
                [
                    icon("icons", "square.grid.2x2"), icon("list", "list.bullet"),
                    icon("columns", "rectangle.split.3x1"), icon("gallery", "squares.below.rectangle"),
                ],
                [icon("group", "square.grid.3x1.below.line.grid.1x2")],
                [icon("new", "plus") { state.isEditorScreen = true }],
            ]
            groups += state.splitsTrash ? [edit, [trash]] : [edit + [trash]]
            groups += [[icon("finder", "macwindow")], [icon("search", "magnifyingglass")]]
            return groups
        }

        // MARK: Slots

        private func icon(_ id: String, _ symbol: String, action: @escaping () -> Void = {}) -> GlassBarSlot {
            GlassBarSlot(id: id, width: 38, help: id, action: action) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium))
            }
        }

        private func pill(_ id: String, _ text: String, width: CGFloat) -> GlassBarSlot {
            GlassBarSlot(id: id, width: width, help: text) {
                Text(text).font(.callout.weight(.bold))
            }
        }
    }
#endif
