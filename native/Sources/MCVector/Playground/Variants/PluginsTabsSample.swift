// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import MCVectorCore
    import SwiftUI

    /// How Browse and Installed change places on the Plugins screen.
    enum PluginsTabsVariant: String, PlaygroundVariant {
        case slide, rise, blur, now

        var title: String {
            switch self {
            case .slide: playgroundText("A 横に滑る", "A Slide")
            case .rise: playgroundText("B 浮き上がる", "B Rise")
            case .blur: playgroundText("C ぼかし", "C Blur")
            case .now: playgroundText("今の動き", "Current")
            }
        }

        var summary: String {
            switch self {
            case .slide:
                playgroundText(
                    "導入済みは右から、検索は左から入る。上の切り替えボタンと同じ向き",
                    "Installed comes in from the right, Browse from the left, like the switch above")
            case .rise:
                playgroundText(
                    "前の画面が先に消え、上から順に浮き上がる", "The old screen leaves first; the new one rises from the top down")
            case .blur:
                playgroundText("サイドバーの開閉と同じぼかしを挟んで入れ替わる", "Changes behind the same blur as opening the sidebar")
            case .now: playgroundText("beta.6の動き。重なったまま薄く入れ替わる", "As in beta 6: a crossfade")
            }
        }

        /// Before the speed chosen in the Playground.
        @MainActor var animation: Animation {
            if Motion.isReduced { return .easeInOut(duration: 0.15) }
            return switch self {
            case .slide: .smooth(duration: 0.42)
            case .rise: .easeOut(duration: 0.14)
            case .blur, .now: .smooth(duration: 0.35)
            }
        }

        @MainActor func transition(from edge: Edge) -> AnyTransition {
            if Motion.isReduced { return .opacity }
            return switch self {
            case .slide: .move(edge: edge)
            case .rise: .asymmetric(insertion: .identity, removal: .opacity)
            case .blur, .now: .opacity
            }
        }
    }

    /// The real cards and rows, with a switch between them.
    struct PluginsTabsSample: View {
        let state: PlaygroundState
        @State private var variant: PluginsTabsVariant = .blur
        @State private var tab: PluginsTab = .browse

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                VariantPicker(
                    label: playgroundText("動き", "Motion"), selection: $variant, summary: \.summary)
                GlassSegmentedPicker(
                    [PluginsTab.browse, .installed], selection: $tab,
                    title: {
                        $0 == .browse
                            ? L10n.t("plugins.browser.tabBrowse") : L10n.t("plugins.browser.tabInstalled", ["count": 6])
                    }
                )
                .fixedSize()
                ZStack(alignment: .topLeading) {
                    switch tab {
                    case .browse: grid.geometryGroup().transition(variant.transition(from: .leading))
                    case .installed: list.geometryGroup().transition(variant.transition(from: .trailing))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 420, alignment: .topLeading)
                .background(.background)
                .clipShape(.rect(cornerRadius: 12))
                .animation(variant.animation.speed(1 / state.slowdown), value: tab)
                .modifier(BlurredChange(isOn: variant == .blur, tab: tab))
            }
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                for candidate in PluginsTabsVariant.allCases where !Task.isCancelled {
                    variant = candidate
                    for _ in 0..<2 where !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(1.1))
                        tab = tab == .browse ? .installed : .browse
                    }
                }
            }
        }

        private static let names = [
            "Chunky", "ViaVersion", "LuckPerms", "WorldEdit", "Simple Voice Chat", "PlaceholderAPI",
        ]

        private var grid: some View {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 14)], spacing: 14) {
                ForEach(Array(Self.names.enumerated()), id: \.element) { index, name in
                    PluginCard(
                        item: PluginItem(record: Self.record(name)), isSelected: false, progress: nil, installed: nil
                    ) {}
                    .modifier(RiseIn(isOn: variant == .rise, index: index, slowdown: state.slowdown))
                }
            }
            .padding(16)
        }

        private var list: some View {
            List(Array(Self.names.enumerated()), id: \.element) { index, name in
                InstalledRow(
                    item: InstalledItem(
                        plugin: InstalledPlugin(
                            fileName: "\(name).jar", enabled: true,
                            origin: PluginOrigin(project: .modrinth(projectId: name), version: "1.0"),
                            update: .upToDate)),
                    iconURL: nil, isEnabled: true, progress: nil, isBusy: false, toggle: {}, update: {}
                )
                .modifier(RiseIn(isOn: variant == .rise, index: index, slowdown: state.slowdown))
            }
            .listStyle(.inset)
        }

        private static func record(_ name: String) -> PluginProjectRecord {
            PluginProjectRecord(
                id: name, slug: name, name: name, author: "author",
                summary: playgroundText("見本のプラグイン。説明がここに入る。", "A sample plugin; its summary goes here."),
                iconUrl: nil, downloads: 12_400_000, compatibility: .compatible,
                projectUrl: "https://example.test/\(name)", source: .modrinth, project: .modrinth(projectId: name),
                supportedVersions: [])
        }
    }

    /// Fades in and rises when it appears, each a little after the one before.
    private struct RiseIn: ViewModifier {
        let isOn: Bool
        let index: Int
        let slowdown: Double
        @State private var isShown = false

        func body(content: Content) -> some View {
            let hidden = isOn && !isShown && !Motion.isReduced
            content
                .opacity(hidden ? 0 : 1)
                .offset(y: hidden ? 14 : 0)
                .onAppear {
                    withAnimation(
                        .smooth(duration: 0.34).delay(0.08 + Double(min(index, 8)) * 0.035).speed(1 / slowdown)
                    ) { isShown = true }
                }
        }
    }

    private struct BlurredChange: ViewModifier {
        let isOn: Bool
        let tab: PluginsTab

        func body(content: Content) -> some View {
            if isOn { content.glassBlurPulse(tab, hold: 0.12, radius: 10) } else { content }
        }
    }
#endif
