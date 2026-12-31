// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import GlassKit
import SwiftUI

/// The welcome tour's pages over the dimmed desktop. Every page is built the same way: a loop or
/// something to choose from, the headline, a line of explanation, the settings that belong to it,
/// and the buttons, which stay where they are while the pages change.
struct TourView: View {
    let flow: TourFlow
    let preferences: TourPreferences
    /// The opening film has put the first page's icon in its place already.
    private let iconIsThere: Bool
    /// "Get Started" on the last page.
    let onFinish: () -> Void
    let onSkip: () -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How many of the first page's parts have come in, from the top.
    @State private var arrived: Int
    @State private var pointer: UnitPoint?

    init(
        flow: TourFlow, preferences: TourPreferences, iconIsThere: Bool = false, onFinish: @escaping () -> Void,
        onSkip: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        self.flow = flow
        self.preferences = preferences
        self.iconIsThere = iconIsThere
        self.onFinish = onFinish
        self.onSkip = onSkip
        self.onClose = onClose
        _arrived = State(initialValue: iconIsThere ? 1 : 0)
    }

    var body: some View {
        GeometryReader { geometry in
            let layout = TourLayout(in: geometry.size)
            ZStack(alignment: .top) {
                TourGlow()
                    .frame(width: 1_900 * layout.unit, height: 1_360 * layout.unit)
                    .position(layout.heroCenter)
                    .opacity(arrived > 0 && !flow.isLeaving ? 1 : 0)
                TourCloseLight(layout: layout)
                    // Around icons its square shape would show.
                    .opacity(arrived > 0 && !flow.isLeaving ? (flow.page.exhibit == .film(flow.page) ? 0.3 : 0.06) : 0)
                VStack(spacing: 0) {
                    hero(layout)
                        .opacity(flow.landing == nil ? 1 : 0)
                        // Only once the flying icon is there in full, and before it moves.
                        .animation(.linear(duration: 0.01).delay(TourEnding.handOver), value: flow.landing)
                    Group {
                        words(layout.unit)
                        settings(layout.unit)
                        buttons(layout.unit)
                    }
                    .opacity(flow.isLeaving ? 0 : 1)
                }
                .padding(.top, layout.top)
                .frame(maxWidth: .infinity)
                TourCarriedItem(flow: flow, layout: layout, markStyle: preferences.assistant.settings.markStyle)
                if let landing = flow.landing {
                    TourFlyingIcon(
                        ending: TourEnding(
                            from: layout.heroCenter, size: TourGathering.iconSize * layout.unit,
                            to: landing.offset(by: geometry.frame(in: .global).origin)),
                        start: flow.flightStart)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .top)
            .contentShape(.rect)
            .onContinuousHover { phase in
                switch phase {
                case .active(let point):
                    pointer = UnitPoint(x: point.x / geometry.size.width, y: point.y / geometry.size.height)
                case .ended:
                    pointer = nil
                }
            }
        }
        .overlay(alignment: .topLeading) {
            if flow.canGoBack(hasAI: preferences.hasAI), !flow.isLeaving {
                corner("chevron.left", L10n.t("onboarding.tour.back")) { move { flow.goBack(hasAI: $0) } }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !flow.isLeaving { corner("xmark", L10n.t("common.close"), onClose).transition(.opacity) }
        }
        .animation(.easeOut(duration: 0.25), value: flow.isLeaving)
        .allowsHitTesting(!flow.isLeaving)
        .environment(\.colorScheme, .dark)
        .environment(\.locale, Locale(identifier: L10n.language))
        .environment(preferences.assistant)
        .task { await arrive() }
    }

    private func move(_ step: (Bool) -> Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.8, bounce: 0.1)) {
            _ = step(preferences.hasAI)
        }
    }

    // MARK: Parts

    private func hero(_ layout: TourLayout) -> some View {
        // Turns a little toward the pointer, like the cards in the app.
        let turn = reduceMotion || flow.isLeaving ? UnitPoint.center : pointer ?? .center
        return ZStack {
            exhibit(layout)
                .frame(width: layout.heroSize.width, height: layout.heroSize.height)
                .id(flow.page.exhibit)
                .transition(TourTurn(flow: flow, distance: layout.size.width * 0.5, isStill: reduceMotion))
        }
        .frame(width: layout.heroSize.width, height: layout.heroSize.height)
        .rotation3DEffect(.degrees(Double(turn.x - 0.5) * 5), axis: (0, 1, 0), perspective: 0.4)
        .rotation3DEffect(.degrees(Double(0.5 - turn.y) * 4), axis: (1, 0, 0), perspective: 0.4)
        .animation(.easeOut(duration: 0.25), value: pointer)
        .modifier(TourArrival(isIn: arrived > 0, rise: 70 * layout.unit, lean: 16))
    }

    @ViewBuilder
    private func exhibit(_ layout: TourLayout) -> some View {
        switch flow.page.exhibit {
        case .film(let page): TourFilm(page: page, unit: layout.unit)
        case .appIcon: TourWelcomeIcon().modifier(TourScaled(unit: layout.unit))
        case .marks: TourMarks(settings: preferences.assistant.settings).modifier(TourScaled(unit: layout.unit))
        case .providers:
            TourProviders(preferences: preferences, choosesModels: flow.page == .models)
                .modifier(TourScaled(unit: layout.unit))
        case .gathering: TourGathering(preferences: preferences).modifier(TourScaled(unit: layout.unit))
        }
    }

    private func words(_ unit: CGFloat) -> some View {
        ZStack {
            VStack(spacing: 9 * unit) {
                Text(L10n.t(flow.page.titleKey))
                    .font(.system(size: 40 * unit, weight: .bold))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(TourArrival(isIn: arrived > 1, rise: 18 * unit))
                Text(L10n.t(flow.textKey))
                    .font(.system(size: 17 * unit))
                    .foregroundStyle(.white.opacity(0.66))
                    .modifier(TourArrival(isIn: arrived > 2, rise: 14 * unit))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .id(flow.page)
            .transition(TourSwap(rise: 14 * unit, delay: 0.12, isStill: reduceMotion))
        }
        .frame(height: 82 * unit)
        .padding(.top, 30 * unit)
    }

    private func settings(_ unit: CGFloat) -> some View {
        ZStack(alignment: .top) {
            Group {
                switch flow.page {
                case .server, .mark, .providers: Color.clear
                case .welcome: TourWelcomeSettings(preferences: preferences)
                case .plugins: TourPluginsSettings(preferences: preferences)
                case .files: TourFilesSettings(preferences: preferences)
                case .editor: TourEditorSettings(editor: preferences.editor)
                case .backups: TourBackupsSettings(preferences: preferences)
                case .assistant: TourAssistantSettings(settings: preferences.assistant.settings)
                case .models: TourModelOrder(preferences: preferences)
                case .ready: TourReadySettings(preferences: preferences)
                }
            }
            .id(flow.page)
            .transition(TourSwap(rise: 12 * unit, delay: 0.2, isStill: reduceMotion))
        }
        // Drawn at the app's own sizes and scaled, since the pictures in it have fixed ones.
        .frame(height: TourLayout.settingsHeight, alignment: .top)
        .scaleEffect(unit)
        .frame(height: TourLayout.settingsHeight * unit)
        .padding(.top, 22 * unit)
        .modifier(TourArrival(isIn: arrived > 3, rise: 14 * unit))
    }

    private func buttons(_ unit: CGFloat) -> some View {
        VStack(spacing: 14 * unit) {
            Button {
                if flow.isLast { onFinish() } else { move { flow.advance(hasAI: $0) } }
            } label: {
                HStack(spacing: 8 * unit) {
                    Text(L10n.t(flow.isLast ? "onboarding.tour.start" : "onboarding.tour.next"))
                        .contentTransition(.opacity)
                    Image(systemName: "arrow.right").imageScale(.small)
                }
                .font(.system(size: 16 * unit, weight: .semibold))
                .frame(minWidth: 132 * unit, minHeight: 28 * unit)
            }
            .glassButtonStyle(prominent: true)
            .controlSize(.extraLarge)
            .buttonBorderShape(.capsule)
            .keyboardShortcut(.defaultAction)
            Button(L10n.t("onboarding.tour.skip"), action: onSkip)
                .buttonStyle(.plain)
                .font(.system(size: 13 * unit))
                .foregroundStyle(.white.opacity(0.62))
                // Nothing is left to skip on the last page.
                .opacity(flow.isLast ? 0 : 1)
                .disabled(flow.isLast)
                .accessibilityHidden(flow.isLast)
        }
        // Without a container of its own, "Skip Tour" is merged with the views around it, and
        // VoiceOver is told that it fills the whole screen.
        .accessibilityElement(children: .contain)
        .padding(.top, 24 * unit)
        .modifier(TourArrival(isIn: arrived > 4, rise: 14 * unit))
    }

    private func corner(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .contentShape(.circle)
                .glassSurface(Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        // As for "Skip Tour": alone in its corner it would be said to fill the whole screen.
        .accessibilityElement(children: .contain)
        .padding(20)
    }

    /// The parts come in one after another; with Reduce Motion all at once.
    private func arrive() async {
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: 0.25)) { arrived = 5 }
            return
        }
        for part in (arrived + 1)...5 {
            withAnimation(.spring(duration: part == 1 ? 0.85 : 0.6, bounce: part == 1 ? 0.14 : 0)) { arrived = part }
            try? await Task.sleep(for: .milliseconds(part == 1 ? 260 : 80))
            guard !Task.isCancelled else { return }
        }
    }
}

/// A page's loop in its frame.
private struct TourFilm: View {
    let page: TourPage
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let url = page.video(language: L10n.language) { TourVideo(url: url, isPlaying: !reduceMotion) }
        }
        .modifier(TourFilmFrame(unit: unit))
        .accessibilityHidden(true)
    }
}

/// The rounded frame around a recording.
struct TourFilmFrame: ViewModifier {
    let unit: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24 * unit, style: .continuous)
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.09, green: 0.1, blue: 0.14))
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.42), .white.opacity(0.1), .white.opacity(0.18)], startPoint: .top,
                        endPoint: .bottom), lineWidth: 1)
            }
            .compositingGroup()
            .shadow(color: .black.opacity(0.5), radius: 44 * unit, y: 26 * unit)
    }
}

/// A light right behind a recording, so that its edges stand out.
struct TourCloseLight: View {
    let layout: TourLayout

    var body: some View {
        RoundedRectangle(cornerRadius: 60 * layout.unit, style: .continuous)
            .fill(Color(red: 0.16, green: 0.34, blue: 1))
            .frame(width: layout.heroSize.width, height: layout.heroSize.height)
            .blur(radius: 70 * layout.unit)
            .position(layout.heroCenter)
            .allowsHitTesting(false)
    }
}

/// Drawn at the size of `TourLayout.hero` and scaled to the screen.
private struct TourScaled: ViewModifier {
    let unit: CGFloat

    func body(content: Content) -> some View {
        content
            .frame(width: TourLayout.hero.width, height: TourLayout.hero.height)
            .scaleEffect(unit)
    }
}

// MARK: Motion

/// The pages stand side by side on a wide curve: one turns away as the next turns in.
private struct TourTurn: Transition {
    let flow: TourFlow
    let distance: CGFloat
    let isStill: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        // Read when the step happens, so that the page that leaves goes the way of this step.
        let way: Double = flow.movesForward ? 1 : -1
        let side = isStill ? 0 : (phase == .willAppear ? way : phase == .didDisappear ? -way : 0)
        content
            .scaleEffect(1 - 0.16 * abs(side))
            .rotation3DEffect(.degrees(-34 * side), axis: (0, 1, 0), perspective: 0.5)
            .offset(x: distance * side)
            .blur(radius: 9 * abs(side))
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

/// Words and settings make room for the next ones on the same spot.
private struct TourSwap: Transition {
    let rise: CGFloat
    let delay: Double
    let isStill: Bool

    func body(content: Content, phase: TransitionPhase) -> some View {
        let moves = !isStill && !phase.isIdentity
        content
            .offset(y: moves ? (phase == .willAppear ? rise : -rise * 0.6) : 0)
            .blur(radius: moves ? 8 : 0)
            .opacity(phase.isIdentity ? 1 : 0)
            // The old ones leave first, so that two lines of text are never on top of each other.
            .animation(
                phase == .didDisappear ? .easeIn(duration: 0.16) : .easeOut(duration: 0.42).delay(delay),
                value: phase.isIdentity)
    }
}

/// Comes up from below, out of a blur. `lean` starts it tipped backward by that many degrees.
private struct TourArrival: ViewModifier {
    let isIn: Bool
    let rise: CGFloat
    var lean = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = !isIn && !reduceMotion
        content
            .rotation3DEffect(.degrees(moves ? lean : 0), axis: (1, 0, 0), perspective: 0.5)
            .scaleEffect(moves && lean > 0 ? 0.92 : 1)
            .offset(y: moves ? rise : 0)
            .blur(radius: moves ? 10 : 0)
            .opacity(isIn ? 1 : 0)
    }
}

/// The blue light the page stands in. It falls off like a bell curve: a straight fade shows its
/// edge on a dark screen.
struct TourGlow: View {
    private static let stops = (0...12).map { index in
        let distance = Double(index) / 12
        let fall = (exp(-4.2 * distance * distance) - exp(-4.2)) / (1 - exp(-4.2))
        let color = Color(red: 0.1 + 0.16 * fall, green: 0.2 + 0.28 * fall, blue: 0.95)
        return Gradient.Stop(color: color.opacity(0.42 * fall), location: distance)
    }

    var body: some View {
        Rectangle()
            .fill(EllipticalGradient(stops: Self.stops, center: .center))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
