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

    /// The tilt for a pointer over a card. Everything drawn on the card (turn, glare, edge)
    /// comes from this one value, so it reads as one sheet of glass.
    struct CardTilt: Equatable {
        /// The pointer from the card's center: -1 at the left or top edge, 1 at the right or bottom.
        var horizontal: Double
        var vertical: Double

        init(pointer: CGPoint, in size: CGSize) {
            horizontal = size.width > 0 ? min(max(pointer.x / size.width * 2 - 1, -1), 1) : 0
            vertical = size.height > 0 ? min(max(pointer.y / size.height * 2 - 1, -1), 1) : 0
        }

        /// The light sits across from the pointer, on the side that comes up.
        var light: UnitPoint { UnitPoint(x: 0.5 - horizontal * 0.5, y: 0.5 - vertical * 0.5) }
        var shade: UnitPoint { UnitPoint(x: 0.5 + horizontal * 0.5, y: 0.5 + vertical * 0.5) }
    }

    /// Tilts a card so the pointer's side sinks. The pointer is read on the card's flat frame:
    /// reading it on the tilted one makes the edge flicker in and out.
    private struct TiltingGlass: ViewModifier {
        let degrees: Double
        let slowdown: Double
        /// Stands in for the pointer during the autoplay.
        var demo: UnitPoint?
        @State private var pointer: CGPoint?
        @State private var size = CGSize.zero

        func body(content: Content) -> some View {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            let point = demo.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) } ?? pointer
            let isActive = point != nil && !Motion.isReduced
            let tilt = CardTilt(pointer: isActive ? point! : CGPoint(x: size.width / 2, y: size.height / 2), in: size)
            content
                // Drawn, not `glassEffect`: the system's glass stays flat behind a turned view.
                .background {
                    shape
                        .fill(.background.secondary.opacity(0.82))
                        .overlay(
                            shape.fill(
                                LinearGradient(
                                    colors: [.white.opacity(0.10), .white.opacity(0.02)], startPoint: .topLeading,
                                    endPoint: .bottomTrailing))
                        )
                        .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                        .shadow(
                            color: .black.opacity(isActive ? 0.28 : 0.10), radius: isActive ? 14 : 5,
                            y: isActive ? 8 : 2)
                }
                .overlay {
                    // Light on the raised side, and the glass edge catching it.
                    shape
                        .fill(
                            RadialGradient(
                                colors: [.white.opacity(0.16), .clear], center: tilt.light, startRadius: 0,
                                endRadius: max(size.width, 1) * 0.75)
                        )
                        .opacity(isActive ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .overlay {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.75), .white.opacity(0.08)], startPoint: tilt.light,
                                endPoint: tilt.shade), lineWidth: 1
                        )
                        .opacity(isActive ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .rotation3DEffect(.degrees(tilt.horizontal * degrees), axis: (0, 1, 0), perspective: 0.5)
                .rotation3DEffect(.degrees(-tilt.vertical * degrees), axis: (1, 0, 0), perspective: 0.5)
                // Follows within a tenth of a second, lies flat again in a fifth, and never bounces.
                .animation(.easeOut(duration: (isActive ? 0.08 : 0.2) * slowdown), value: tilt)
                .animation(.easeOut(duration: 0.2 * slowdown), value: isActive)
                .contentShape(shape)
                .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                .onContinuousHover { phase in
                    if case .active(let location) = phase { pointer = location } else { pointer = nil }
                }
        }
    }

    /// The same plugin cards twice, one column per strength.
    struct CardTiltSample: View {
        let state: PlaygroundState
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
                                card(sample).modifier(
                                    TiltingGlass(degrees: variant.degrees, slowdown: state.slowdown, demo: demo))
                            }
                        }
                        .frame(maxWidth: 340)
                    }
                }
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
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                }
            }
            .padding(14)
        }
    }
#endif
