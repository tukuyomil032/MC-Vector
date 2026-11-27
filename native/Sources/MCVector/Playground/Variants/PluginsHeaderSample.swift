// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// The Plugins header candidates, at a width you can change, over a strip
    /// of cards so the alignment with the content shows.
    struct PluginsHeaderSample: View {
        @Bindable var state: PlaygroundState
        @State private var width = 900.0

        private let tabs = ["browse", "installed"]
        private let sources = ["modrinth", "hangar", "spigot"]
        private let categories = ["all", "adventure", "economy", "management", "optimization"]
        private let sorts = ["relevance", "downloads", "updated", "newest"]

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                VariantPicker(label: playgroundText("並び", "Layout"), selection: $state.pluginsHeader) { $0.summary }
                HStack {
                    Text(playgroundText("幅", "Width")).font(.callout.weight(.semibold)).frame(
                        width: 96, alignment: .leading)
                    Slider(value: $width, in: 560...1400).frame(width: 300)
                    Text("\(Int(width)) pt").monospacedDigit().foregroundStyle(.secondary)
                }
                VStack(spacing: 0) {
                    header
                        .controlSize(.large)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .animation(Motion.standard, value: state.pluginsHeader)
                    Divider()
                    cards
                }
                .frame(width: width)
                .background(.background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }

        @ViewBuilder private var header: some View {
            switch state.pluginsHeader {
            case .sourcesBelow:
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        tabSwitch
                        count
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 12) {
                        sourceSwitch
                        searchField
                        categoryChoice
                        sortChoice
                    }
                }
            case .stretch:
                VStack(spacing: 10) {
                    HStack(spacing: 12) {
                        tabSwitch
                        count
                        Spacer(minLength: 0)
                        sourceSwitch
                    }
                    HStack(spacing: 12) {
                        searchField
                        categoryChoice
                        sortChoice
                    }
                }
            case .oneRow:
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        tabSwitch
                        sourceSwitch
                        searchField.frame(minWidth: 200)
                        categoryChoice
                        sortChoice
                    }
                    VStack(spacing: 10) {
                        HStack(spacing: 12) {
                            tabSwitch
                            count
                            Spacer(minLength: 0)
                            sourceSwitch
                        }
                        HStack(spacing: 12) {
                            searchField
                            categoryChoice
                            sortChoice
                        }
                    }
                }
            case .sourceMenu:
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        tabSwitch
                        count
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 12) {
                        GlassChoiceButton(
                            symbol: "shippingbox", selection: $state.source, options: sources, title: sourceTitle
                        )
                        .fixedSize()
                        searchField
                        categoryChoice
                        sortChoice
                    }
                }
            }
        }

        private var tabSwitch: some View {
            GlassSegmentedPicker(
                tabs, selection: $state.tab,
                title: {
                    $0 == "browse" ? playgroundText("検索", "Browse") : playgroundText("導入済み (1)", "Installed (1)")
                },
                symbol: { $0 == "browse" ? "magnifyingglass" : "checkmark.circle" }
            )
            .fixedSize()
        }

        private var count: some View {
            Text(playgroundText("12,627 件", "12,627 results")).foregroundStyle(.secondary).fixedSize()
        }

        private var sourceSwitch: some View {
            GlassSegmentedPicker(sources, selection: $state.source, title: sourceTitle).fixedSize()
        }

        private var searchField: some View {
            GlassSearchField(
                text: $state.query,
                prompt: playgroundText("\(sourceTitle(state.source)) で検索…", "Search \(sourceTitle(state.source))…"),
                clearLabel: playgroundText("消す", "Clear")
            )
            .frame(maxWidth: .infinity)
        }

        private var categoryChoice: some View {
            GlassChoiceButton(
                symbol: "line.3.horizontal.decrease.circle", selection: $state.category, options: categories,
                title: categoryTitle
            )
            .fixedSize()
        }

        private var sortChoice: some View {
            GlassChoiceButton(symbol: "arrow.up.arrow.down", selection: $state.sort, options: sorts, title: sortTitle)
                .fixedSize()
        }

        private var cards: some View {
            HStack(spacing: 14) {
                ForEach(["VeinMiner", "Simple Voice Chat", "Let Me Despawn"], id: \.self) { name in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(name).font(.headline)
                        Text("Lorem ipsum dolor sit amet").foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(20)
        }

        private func sourceTitle(_ source: String) -> String {
            ["modrinth": "Modrinth", "hangar": "Hangar", "spigot": "SpigotMC"][source] ?? source
        }

        private func categoryTitle(_ category: String) -> String {
            switch category {
            case "all": playgroundText("すべてのカテゴリ", "All Categories")
            case "adventure": playgroundText("冒険", "Adventure")
            case "economy": playgroundText("経済", "Economy")
            case "management": playgroundText("管理", "Management")
            default: playgroundText("最適化", "Optimization")
            }
        }

        private func sortTitle(_ sort: String) -> String {
            switch sort {
            case "relevance": playgroundText("関連度", "Relevance")
            case "downloads": playgroundText("ダウンロード数", "Downloads")
            case "updated": playgroundText("更新日", "Updated")
            default: playgroundText("新着", "Newest")
            }
        }
    }
#endif
