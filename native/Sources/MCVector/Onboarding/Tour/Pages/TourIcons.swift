// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import GlassKit
import SwiftUI

/// The app's icon on the first page.
struct TourWelcomeIcon: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// It floats up and down a little.
    static func lift(at date: Date) -> Double { 5 * sin(date.timeIntervalSinceReferenceDate * 1.1) }

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            TourItemView(item: .appIcon, size: TourOpening.iconSize)
                .shadow(color: .black.opacity(0.5), radius: 40, y: 26)
                .offset(y: reduceMotion ? 0 : Self.lift(at: context.date))
        }
        .accessibilityHidden(true)
    }
}

/// The assistant's four marks: they come out of the middle, fan out in an arc and settle in a row.
struct TourMarks: View {
    @Bindable var settings: AssistantSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.together

    enum Stage { case together, arc, row }

    /// Where a mark is, from the middle, and how far it leans.
    static func place(_ index: Int, of count: Int, at stage: Stage) -> (offset: CGSize, angle: Double) {
        let step = Double(index) - Double(count - 1) / 2
        switch stage {
        case .together: return (CGSize(width: 0, height: 30), step * 10)
        case .arc:
            let angle = step * 30 * .pi / 180
            // On a circle whose middle is below, like cards held in a hand.
            return (CGSize(width: sin(angle) * 290, height: (1 - cos(angle)) * 290 - 60), step * 30)
        case .row: return (CGSize(width: step * 158, height: 0), 0)
        }
    }

    var body: some View {
        let styles = AssistantMarkStyle.allCases
        ZStack {
            ForEach(Array(styles.enumerated()), id: \.element) { index, style in
                let place = Self.place(index, of: styles.count, at: stage)
                mark(style)
                    .rotationEffect(.degrees(place.angle))
                    .offset(place.offset)
                    .scaleEffect(stage == .together ? 0.4 : 1)
                    .opacity(stage == .together ? 0 : 1)
                    .animation(
                        stage == .arc
                            ? .spring(duration: 0.6, bounce: 0.3).delay(0.06 * Double(index))
                            : .spring(duration: 0.65, bounce: 0.22).delay(0.05 * Double(index)), value: stage)
            }
        }
        .task {
            guard !reduceMotion else {
                stage = .row
                return
            }
            try? await Task.sleep(for: .milliseconds(320))
            stage = .arc
            try? await Task.sleep(for: .milliseconds(760))
            stage = .row
        }
    }

    private func mark(_ style: AssistantMarkStyle) -> some View {
        let isSelected = settings.markStyle == style
        let title = L10n.t("native.assistant.settings.mark.\(style.rawValue)")
        return Button {
            withAnimation(Motion.snappy) { settings.markStyle = style }
        } label: {
            VStack(spacing: 16) {
                TourIconTilt(size: 92) { TourItemView(item: .mark, size: 92, markStyle: style) }
                    .overlay(alignment: .bottomTrailing) { TourPickedBadge(isPicked: isSelected) }
                    .frame(width: 128, height: 128)
                Text(title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.62))
                    .opacity(stage == .row ? 1 : 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(TourLiftStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The check mark at the corner of a picked icon.
struct TourPickedBadge: View {
    let isPicked: Bool

    var body: some View {
        ZStack {
            if isPicked {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 28))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, Color.accentColor)
                    .shadow(color: .black.opacity(0.4), radius: 5, y: 2)
                    .transition(.motionPop)
            }
        }
        .offset(x: 10, y: 8)
    }
}

/// Grows a little under the pointer and gives way when pressed.
struct TourLiftStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Lift(configuration: configuration) }

    private struct Lift: View {
        let configuration: Configuration
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.94 : isHovering ? 1.05 : 1)
                .animation(.spring(duration: 0.3, bounce: 0.3), value: configuration.isPressed)
                .animation(.spring(duration: 0.35, bounce: 0.2), value: isHovering)
                .onHover { isHovering = $0 }
        }
    }
}

/// What the tour has shown comes together and becomes the app.
struct TourGathering: View {
    let preferences: TourPreferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.outside

    enum Stage { case outside, ring, together }

    static let ringStart = 0.25
    static let gatheringStart = 1.55
    /// When the app's icon stands where the pieces went. The light and the taps lead up to it.
    static let merge = gatheringStart + 0.5

    /// The app's icon, before the page is scaled to the screen. The tour's ending starts from it.
    static let iconSize: CGFloat = 250

    private enum Piece: Hashable {
        case item(TourItem)
        case provider(ProviderKind)
    }

    private var pieces: [Piece] {
        let providers = ProviderKind.allCases.filter(preferences.uses)
        let items: [TourItem] = [.plugin, .pluginsFolder, .configFile, .archive]
        // Apple Intelligence and the assistant's mark are the same symbol.
        return (items + (providers.contains(.appleIntelligence) ? [] : [.mark])).map(Piece.item)
            + providers.map(Piece.provider)
    }

    /// A piece's distance from the middle and its place on the ring, in turns.
    static func place(_ index: Int, of count: Int, at stage: Stage) -> CGSize {
        let turn = Double(index) / Double(max(count, 1)) + (stage == .together ? 0.42 : stage == .ring ? 0.1 : 0)
        let radius = stage == .outside ? 330.0 : stage == .ring ? 165 : 0
        return CGSize(width: cos(turn * 2 * .pi) * radius * 1.25, height: sin(turn * 2 * .pi) * radius)
    }

    var body: some View {
        let pieces = pieces
        ZStack {
            ForEach(Array(pieces.enumerated()), id: \.element) { index, piece in
                picture(piece)
                    .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                    .scaleEffect(stage == .together ? 0.25 : stage == .ring ? 1 : 0.6)
                    .modifier(TourOrbit(place: Self.place(index, of: pieces.count, at: stage)))
                    .opacity(stage == .ring ? 1 : 0)
                    .animation(
                        stage == .together
                            ? .easeIn(duration: 0.5).delay(0.03 * Double(index))
                            : .spring(duration: 0.8, bounce: 0.18).delay(0.05 * Double(index)), value: stage)
            }
            TourItemView(item: .appIcon, size: Self.iconSize)
                .shadow(color: .black.opacity(0.5), radius: 40, y: 26)
                .scaleEffect(stage == .together ? 1 : 0.3)
                .opacity(stage == .together ? 1 : 0)
                .animation(.spring(duration: 0.7, bounce: 0.34).delay(stage == .together ? 0.42 : 0), value: stage)
        }
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else {
                stage = .together
                return
            }
            try? await Task.sleep(for: .seconds(Self.ringStart))
            stage = .ring
            try? await Task.sleep(for: .seconds(Self.gatheringStart - Self.ringStart))
            stage = .together
        }
    }

    @ViewBuilder
    private func picture(_ piece: Piece) -> some View {
        switch piece {
        case .item(let item):
            TourItemView(item: item, size: 74, markStyle: preferences.assistant.settings.markStyle)
        case .provider(let provider): ProviderIcon(provider: provider, size: 62)
        }
    }
}

/// Moves on a curve around the middle instead of straight across it.
private struct TourOrbit: ViewModifier, Animatable {
    private var radius: Double
    private var angle: Double

    init(place: CGSize) {
        radius = hypot(place.width, place.height)
        angle = atan2(place.height, place.width)
    }

    nonisolated var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(radius, angle) }
        set { (radius, angle) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        content.offset(x: cos(angle) * radius, y: sin(angle) * radius)
    }
}
