// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// How the light around the screen behaves.
enum TourGlowStyle: String, CaseIterable, Identifiable, Sendable {
    case calm, breath, waves, bulge, flow, push, beat, lap, grow, fire

    var id: String { rawValue }

    /// How fast colors and waves drift. Fixed for each style: the shader multiplies the whole
    /// time by it, so changing it on the way would make everything jump.
    var speed: Double {
        switch self {
        case .waves: 0.9
        case .bulge, .push, .flow: 0.5
        case .grow: 0.4
        case .calm, .breath, .beat, .lap: 0.2
        case .fire: 0.12
        }
    }
}

/// What the light answers to.
enum TourGlowEvent: Sendable {
    case setting, next, back, merge

    var strength: Double {
        switch self {
        case .setting: 0.35
        case .next, .back: 0.75
        case .merge: 1.25
        }
    }
}

struct TourGlowPulse: Equatable, Sendable {
    let event: TourGlowEvent
    /// Seconds on the light's own clock. A merge is announced ahead of time and builds up to it.
    let start: Double
}

/// The light at one moment. Lengths are in points on a screen 900 points high.
struct TourGlowLook: Equatable, Sendable {
    /// A second light over the first that shows only in a moving place.
    enum Spot: Equatable, Sendable {
        /// A bright stretch at `center`, 0 at the left edge and 1 at the right.
        case band(center: Double)
        /// A ring around the middle of the lower edge, where the button is.
        case ring(reach: Double)
        /// The new colors have come `share` of the way around, from below on both sides.
        case lap(share: Double)
    }

    var width: Double
    var reach: Double
    /// How far the edge is pushed out of shape.
    var flame: Double
    var opacity = 0.85
    var spot: Spot?
    /// How strongly the spot shows.
    var spotOpacity = 0.0
}

/// How much of it; the UI Playground changes these.
struct TourGlowTuning: Equatable, Sendable {
    var strength = 1.0
    var width = 1.0
    var distortion = 1.0
}

/// Works the light out for any moment. Every answer to an event starts from nothing and goes back
/// to nothing, and answers add up, so pressing quickly never makes the light jump.
enum TourGlowMotion {
    static let sweep = 0.95
    static let buildUp = 1.0
    /// After this many seconds nothing is left of a pulse.
    static let memory = 5.0

    static func look(
        _ style: TourGlowStyle, at time: Double, progress: Double = 0, pulses: [TourGlowPulse] = [],
        tuning: TourGlowTuning = TourGlowTuning()
    ) -> TourGlowLook {
        let answer = answer(at: time, pulses: pulses, shape: style == .beat ? beat : swell)
        let push = answer * tuning.strength
        var look = TourGlowLook(width: 3.5, reach: 24, flame: 0.15)
        look.opacity = min(0.85 + 0.15 * push, 1)
        switch style {
        case .calm:
            look.reach += 14 * push
            look.width += 1 * push
        case .breath:
            let breath = 0.5 - 0.5 * cos(time * 2 * .pi / 5)
            look.reach += 16 * breath + 44 * push
            look.width += 2 * breath + 3 * push
        case .waves:
            look.reach = 30
            look.flame = 1.7 + 3.2 * push
        case .bulge:
            look.reach = 28
            look.flame = 0.2 + 7 * push
            look.width += 1.5 * push
        case .flow, .push:
            look.reach += 6 * push
        case .beat:
            look.reach += 42 * push
            look.width += 6 * push
        case .lap:
            look.reach += 16 * push
        case .grow:
            look.width = 2.5 + 4 * progress + 2 * push
            look.reach = 18 + 28 * progress + 10 * push
            look.flame = 0.15 + 2 * progress + 2 * push
        case .fire:
            look.reach = 28
            look.width = 6
            look.flame = 0.55
        }
        look.width *= tuning.width
        look.reach *= tuning.width
        look.flame *= tuning.distortion
        (look.spot, look.spotOpacity) = spot(style, at: time, pulses: pulses, strength: tuning.strength)
        return look
    }

    /// The light behind a spot: thicker and more out of shape than the one below it.
    static func spotLook(_ look: TourGlowLook, tuning: TourGlowTuning) -> TourGlowLook {
        var bright = look
        if case .lap = look.spot { return bright }
        bright.width = (look.width + 3 * tuning.width)
        bright.reach = 40 * tuning.width
        bright.flame = 4.5 * tuning.distortion
        return bright
    }

    private static func spot(
        _ style: TourGlowStyle, at time: Double, pulses: [TourGlowPulse], strength: Double
    ) -> (TourGlowLook.Spot?, Double) {
        // Only the newest one: a press during a sweep starts it again.
        // One stroke belongs to a change of page; nothing else paints or cuts it short.
        let began = { (pulse: TourGlowPulse) in
            pulse.start <= time && (style != .lap || pulse.event == .next || pulse.event == .back)
        }
        guard let pulse = pulses.last(where: began) else { return (nil, 0) }
        let share = (time - pulse.start) / sweep
        guard share < 1 else { return (nil, 0) }
        let shown = min(sin(share * .pi) * (0.55 + 0.6 * pulse.event.strength) * strength, 1)
        switch style {
        case .flow:
            // The pages move to the left on the way forward, and so does the light.
            let way = -0.2 + 1.4 * ease(share)
            return (.band(center: pulse.event == .back ? way : 1 - way), shown)
        case .push: return (.ring(reach: ease(share)), shown)
        case .lap: return (.lap(share: ease(share)), 1)
        default: return (nil, 0)
        }
    }

    // MARK: Curves

    private static func answer(at time: Double, pulses: [TourGlowPulse], shape: (Double) -> Double) -> Double {
        let sum = pulses.reduce(0) { sum, pulse in
            let age = time - pulse.start
            let height = pulse.event == .merge ? merge(age) : shape(age)
            return sum + pulse.event.strength * height
        }
        // Several at once get larger, but never fill the screen.
        return sum < 1 ? sum : 1 + 0.6 * tanh((sum - 1) / 0.6)
    }

    /// Up at once, back slowly.
    static func swell(_ age: Double) -> Double {
        guard age > 0 else { return 0 }
        return ease(age / 0.18) * exp(-2.6 * max(age - 0.18, 0)) * fade(age)
    }

    /// Two beats, the second one smaller.
    static func beat(_ age: Double) -> Double {
        let single = { (age: Double) in age > 0 ? ease(age / 0.09) * exp(-9 * max(age - 0.09, 0)) : 0 }
        return (single(age) + 0.7 * single(age - 0.27)) * fade(age)
    }

    /// Grows while the icons come together, flares up as they become one.
    static func merge(_ age: Double) -> Double {
        if age < 0 { return 0.45 * ease(1 + age / buildUp) }
        return (0.45 + 0.55 * ease(age / 0.12)) * exp(-1.7 * max(age - 0.12, 0)) * fade(age)
    }

    private static func fade(_ age: Double) -> Double { 1 - ease((age - memory + 1.5) / 1.5) }

    static func ease(_ share: Double) -> Double {
        let share = min(max(share, 0), 1)
        return share * share * (3 - 2 * share)
    }
}
