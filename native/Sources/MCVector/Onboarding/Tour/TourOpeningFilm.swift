// SPDX-License-Identifier: GPL-3.0-or-later

import GlassIntroKit
import SwiftUI

/// `TourOpening` drawn at one moment.
struct TourOpeningFilm: View {
    let time: Double
    let isPlaying: Bool

    var body: some View {
        GeometryReader { geometry in
            let layout = TourLayout(in: geometry.size)
            let unit = layout.unit
            ZStack {
                TourGlow()
                    .frame(width: 1_900 * unit, height: 1_360 * unit)
                    .opacity(TourOpening.ease(time, 0.2, 1.4))
                    .position(layout.heroCenter)
                TourCloseLight(layout: layout).opacity(TourOpening.closeLight(at: time))
                ForEach(TourOpening.clips.indices, id: \.self) { index in
                    clip(index, layout)
                }
                hello(layout)
                icon(layout)
                words(layout)
            }
        }
        .accessibilityHidden(true)
    }

    private func clip(_ index: Int, _ layout: TourLayout) -> some View {
        let clip = TourOpening.clips[index]
        // It is there from the start, unseen, so that its first picture is ready.
        let card = TourOpening.card(index, at: time) ?? .init(opacity: 0)
        return ZStack {
            if let url = clip.page.video(language: L10n.language) {
                TourClip(url: url, start: clip.start, isPlaying: isPlaying && card.opacity > 0)
            }
        }
        .modifier(TourFilmFrame(unit: layout.unit))
        .frame(width: layout.heroSize.width, height: layout.heroSize.height)
        .rotation3DEffect(.degrees(card.turn), axis: (0, 1, 0), perspective: 0.5)
        .scaleEffect(card.scale)
        .blur(radius: card.blur * layout.unit)
        .opacity(card.opacity)
        .position(place(card.across, card.down, layout))
    }

    @ViewBuilder
    private func hello(_ layout: TourLayout) -> some View {
        if let hello = TourOpening.hello(at: time) {
            let width = TourOpening.helloWidth * layout.unit
            // A light behind the thin glass, so that it can be read on the dark.
            HelloWriting.outline(
                from: hello.lowerBound, through: hello.upperBound, center: layout.heroCenter, width: width
            )
            .fill(Color(red: 0.62, green: 0.77, blue: 1))
            .blur(radius: 9 * layout.unit)
            .opacity(0.7)
            HelloWriting(from: hello.lowerBound, through: hello.upperBound, center: layout.heroCenter, width: width)
        }
    }

    @ViewBuilder
    private func icon(_ layout: TourLayout) -> some View {
        let end = HelloWriting.pen(at: 1, center: .zero, width: TourOpening.helloWidth).point
        if let icon = TourOpening.icon(at: time, pen: (end.x, end.y)) {
            TourItemView(item: .appIcon, size: TourOpening.iconSize)
                .shadow(color: .black.opacity(0.5), radius: 40, y: 26)
                // Floats as it does on the first page, so that nothing jumps when that takes over.
                .offset(y: TourWelcomeIcon.lift(at: .now))
                .scaleEffect(icon.size / TourOpening.iconSize * layout.unit)
                .opacity(icon.opacity)
                .position(place(icon.across, icon.down, layout))
        }
    }

    @ViewBuilder
    private func words(_ layout: TourLayout) -> some View {
        if let words = TourOpening.words(at: time) {
            let name = words.clip.map { L10n.t("onboarding.tour.opening.\(TourOpening.clips[$0].page.rawValue)") }
            let below = Double(TourLayout.hero.height) / 2 + 66
            Text(name ?? "MC-Vector")
                .font(.system(size: 46 * layout.unit, weight: .bold))
                .foregroundStyle(.white)
                .blur(radius: 8 * (1 - words.opacity))
                .opacity(words.opacity)
                .position(place(0, below + words.rise, layout))
        }
    }

    private func place(_ across: Double, _ down: Double, _ layout: TourLayout) -> CGPoint {
        CGPoint(x: layout.heroCenter.x + across * layout.unit, y: layout.heroCenter.y + down * layout.unit)
    }
}
