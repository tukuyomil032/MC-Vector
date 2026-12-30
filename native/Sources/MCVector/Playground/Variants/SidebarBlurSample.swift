// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import SwiftUI

    /// How long the content stays blurred while the sidebar opens or closes.
    enum SidebarBlurVariant: String, PlaygroundVariant {
        case long, short

        var title: String {
            switch self {
            case .long: playgroundText("A 長め（採用）", "A Long (chosen)")
            case .short: playgroundText("B 短め", "B Short")
            }
        }

        var summary: String {
            switch self {
            case .long:
                playgroundText("約0.73秒。サイドバーが止まったあとも少しぼけている", "About 0.73 s; still soft after the sidebar stops")
            case .short:
                playgroundText("約0.5秒。サイドバーが止まるころに晴れ始める", "About 0.5 s; clears as the sidebar stops")
            }
        }

        /// Seconds at the full blur; coming and clearing take 0.25 s more.
        var hold: Double { self == .long ? 0.48 : 0.25 }
    }

    /// A dashboard-like page beside the Playground's own sidebar: the sidebar is the real
    /// one, so its speed is the system's, and only the page blurs.
    struct SidebarBlurSample: View {
        @Bindable var state: PlaygroundState

        var body: some View {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 20) {
                    VariantPicker(
                        label: playgroundText("長さ", "Length"), selection: $state.sidebarBlur, summary: \.summary)
                    Button(playgroundText("サイドバーを開閉", "Toggle Sidebar"), systemImage: "sidebar.left") { toggle() }
                        .glassButtonStyle(prominent: true)
                }
                page.glassBlurPulse(
                    state.columnVisibility == .detailOnly, hold: state.sidebarBlur.hold, radius: 10)
            }
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                for _ in 0..<state.autoplayRepeats {
                    for variant in SidebarBlurVariant.allCases where !Task.isCancelled {
                        state.sidebarBlur = variant
                        for _ in 0..<2 where !Task.isCancelled {
                            try? await Task.sleep(for: .seconds(1.2))
                            toggle()
                        }
                    }
                }
            }
        }

        private func toggle() {
            withAnimation { state.columnVisibility = state.columnVisibility == .detailOnly ? .all : .detailOnly }
        }

        private var page: some View {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 14) {
                    tile(playgroundText("ステータス", "Status"), "waveform.path.ecg", playgroundText("オンライン", "Online"))
                    tile(playgroundText("サーバー情報", "Server"), "server.rack", "Paper 1.21.10")
                }
                HStack(alignment: .top, spacing: 14) {
                    tile("CPU", "cpu", "18%")
                    tile(playgroundText("メモリ", "Memory"), "memorychip", "2.4 GB")
                    tile("TPS", "gauge.with.dots.needle.67percent", "20.0")
                }
            }
        }

        private func tile(_ title: String, _ symbol: String, _ value: String) -> some View {
            VStack(alignment: .leading, spacing: 12) {
                Label(title, systemImage: symbol).font(.headline)
                Text(value).font(.title.weight(.semibold)).monospacedDigit()
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
#endif
