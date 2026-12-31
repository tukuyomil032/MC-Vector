// SPDX-License-Identifier: GPL-3.0-or-later

import Aurora
import SwiftUI

/// The light around the whole screen during the tour. It never takes a click.
struct TourEdgeGlow: View {
    let glow: EdgeGlow
    var cornerRadius: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let shrink = Self.shrink(for: geometry.size)
            let size = CGSize(width: geometry.size.width / shrink, height: geometry.size.height / shrink)
            let unit = min(max(geometry.size.height / 900, 0.3), 1.6) / shrink
            // With Reduce Motion the shape stands still; only the colors change from page to page.
            TimelineView(.animation) { context in
                let time = glow.time(at: context.date)
                let look = TourGlowMotion.look(
                    reduceMotion ? .calm : glow.style, at: time, progress: glow.progress,
                    pulses: reduceMotion ? [] : glow.pulses, tuning: glow.tuning)
                layers(look, time: time, unit: unit, cornerRadius: cornerRadius / shrink)
                    .frame(width: size.width, height: size.height)
                    .drawingGroup()
                    .scaleEffect(shrink, anchor: .topLeading)
            }
        }
        // The shader's clock starts with the view, and each style has its own speed.
        .id(glow.style)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// The shader works out every pixel of the screen, the dark middle too, which is too much for an
    /// M1 beside a film. The light is soft, so a large one is drawn small and enlarged.
    static func shrink(for size: CGSize) -> CGFloat { size.height > 600 ? 3 : 1 }

    /// Both lights stay for good and only their masks change: a light that is made anew starts with
    /// its first appearance, which is dark.
    @ViewBuilder
    private func layers(_ look: TourGlowLook, time: Double, unit: CGFloat, cornerRadius: CGFloat) -> some View {
        let palette = glow.palette(at: time)
        if hasSpot {
            let (old, new) = glow.style == .lap ? glow.strokePalettes : (palette, palette)
            let paints = if case .lap = look.spot { true } else { false }
            ZStack {
                light(look, paints ? old : new, unit, cornerRadius)
                    .mask { TourGlowMask(spot: look.spot, isBase: true) }
                light(paints ? look : TourGlowMotion.spotLook(look, tuning: glow.tuning), new, unit, cornerRadius)
                    .mask { TourGlowMask(spot: look.spot, isBase: false) }
                    .opacity(look.spotOpacity)
            }
        } else {
            light(look, palette, unit, cornerRadius)
        }
    }

    private var hasSpot: Bool { !reduceMotion && [.flow, .push, .lap].contains(glow.style) }

    private func light(_ look: TourGlowLook, _ palette: AuroraGlow.Palette, _ unit: CGFloat, _ cornerRadius: CGFloat)
        -> some View
    {
        let isFire = glow.style == .fire && !reduceMotion
        var profile = AuroraGlow.Style.dramatic.profile
        if !isFire { profile.flameBaseline = Float(look.flame) }
        let light = AuroraGlow(profile: profile)
            .palette(palette)
            .cornerRadius(cornerRadius)
            .borderWidth(look.width * unit)
            .glowSize(look.reach * unit)
            .speed(reduceMotion ? 0 : glow.style.speed)
            .burstsOnAppear(isFire)
            .introOnAppear(!reduceMotion)
            .introStyle(.borderFill)
            .introDuration(1.1)
            .direction(.bottomToTop)
            .washPeak(0)
        return (isFire ? light.burster(glow.burster) : light).opacity(look.opacity)
    }
}

/// Where the two lights show.
private struct TourGlowMask: View {
    let spot: TourGlowLook.Spot?
    let isBase: Bool

    var body: some View {
        GeometryReader { geometry in
            switch spot {
            case .lap(let share):
                lap(share)
            case _ where isBase:
                Color.white
            case .band(let center):
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: center - 0.24), .init(color: .white, location: center),
                        .init(color: .clear, location: center + 0.24),
                    ], startPoint: .leading, endPoint: .trailing)
            case .ring(let reach):
                RadialGradient(
                    stops: [
                        .init(color: .white.opacity(1 - reach), location: 0), .init(color: .white, location: 0.7),
                        .init(color: .clear, location: 1),
                    ], center: .bottom, startRadius: 0, endRadius: geometry.size.width * (0.12 + 0.75 * reach))
            case nil:
                Color.clear
            }
        }
    }

    /// What the new colors have reached, from below around both sides; for the base, the rest.
    private func lap(_ share: Double) -> some View {
        let half = 0.56 * share
        let (inside, outside): (Color, Color) = isBase ? (.clear, .white) : (.white, .clear)
        return AngularGradient(
            stops: [
                .init(color: share > 0 ? inside : outside, location: max(half - 0.06, 0)),
                .init(color: half < 0.5 ? outside : inside, location: min(half, 0.5)),
                .init(color: half < 0.5 ? outside : inside, location: max(1 - half, 0.5)),
                .init(color: share > 0 ? inside : outside, location: min(1 - half + 0.06, 1)),
            ], center: .center, startAngle: .degrees(90), endAngle: .degrees(450))
    }
}
