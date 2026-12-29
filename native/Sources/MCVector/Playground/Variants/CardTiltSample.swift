// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import GlassKit
    import MCVectorCore
    import SwiftUI

    /// How far a plugin card tilts towards the pointer.
    enum CardTiltVariant: String, PlaygroundVariant {
        case subtle, strong

        var title: String {
            switch self {
            case .subtle: playgroundText("A 控えめ（4°、採用）", "A Subtle (4°, chosen)")
            case .strong: playgroundText("B しっかり（7.5°）", "B Strong (7.5°)")
            }
        }

        var degrees: Double { self == .subtle ? 4 : 7.5 }
    }

    /// The same plugin cards twice, one column per strength.
    struct CardTiltSample: View {
        let state: PlaygroundState
        /// Stands in for the pointer during the autoplay.
        @State private var demo: UnitPoint?

        private struct Sample: Identifiable {
            let id: String
            let author: String
            let summary: String
            let downloads: UInt64
            let compatibility: PluginCompatibility
        }

        private static let samples = [
            Sample(
                id: "Chunky", author: "pop4959", summary: "Pre-generates chunks, quickly and efficiently.",
                downloads: 12_400_000, compatibility: .compatible),
            Sample(
                id: "Simple Voice Chat", author: "henkelmax",
                summary: "Adds proximity voice chat to your server, with groups and an own settings screen.",
                downloads: 58_100_000, compatibility: .unknown),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Text(playgroundText("カードの上でカーソルを動かす", "Move the pointer over the cards"))
                        .foregroundStyle(.secondary)
                    Button(playgroundText("自動で動かす", "Autoplay"), systemImage: "play.fill") { state.autoplayRun += 1 }
                        .glassButtonStyle()
                }
                HStack(alignment: .top, spacing: 24) {
                    ForEach(CardTiltVariant.allCases) { variant in
                        VStack(alignment: .leading, spacing: 14) {
                            Text(variant.title).font(.headline)
                            ForEach(Self.samples) { sample in
                                card(sample)
                                    .glassTilt(degrees: variant.degrees, in: .rect(cornerRadius: 14))
                            }
                        }
                        .frame(maxWidth: 340)
                    }
                }
                .environment(\.glassScriptedPointer, demo)
            }
            .task(id: state.autoplayRun) {
                guard state.autoplayRun > 0 else { return }
                // Once around the card's edge, then off it.
                let steps = 180 * state.autoplayRepeats
                for step in 0...steps where !Task.isCancelled {
                    let angle = Double(step) / 180 * 2 * .pi
                    demo = UnitPoint(x: 0.5 + cos(angle) * 0.46, y: 0.5 + sin(angle) * 0.46)
                    try? await Task.sleep(for: .milliseconds(16))
                }
                demo = nil
            }
        }

        private func card(_ sample: Sample) -> some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    PluginIcon(url: nil, name: sample.id)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sample.id).font(.headline)
                        Text(sample.author).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                Text(sample.summary).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
                HStack(spacing: 8) {
                    DownloadCount(downloads: sample.downloads)
                    CompatibilityBadge(compatibility: sample.compatibility)
                    Spacer(minLength: 0)
                    Button(L10n.t("plugins.install.button"), systemImage: "arrow.down.to.line") {}
                        .glassButtonStyle(prominent: true)
                        .controlSize(.small)
                }
            }
            .padding(14)
        }
    }
#endif
