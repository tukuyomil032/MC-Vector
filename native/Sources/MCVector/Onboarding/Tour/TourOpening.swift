// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// The film before the first page, worked out for any moment: glass writes "hello", which gathers
/// into the app's icon; recordings of the app fly in one after another and stay around, small;
/// then all of them gather into the icon, which is already the one of the first page.
/// Places are counted from the middle of `TourLayout`'s loop, in its units.
enum TourOpening {
    static let duration = 14.4
    static let helloWidth: CGFloat = 430
    static let iconSize = 250.0

    /// A recording and the second of it that the film begins with.
    struct Clip: Sendable {
        let page: TourPage
        let start: Double
    }

    static let clips = [
        Clip(page: .server, start: 3.6), Clip(page: .plugins, start: 2.6), Clip(page: .files, start: 5.9),
        Clip(page: .assistant, start: 5.4),
    ]

    static func start(of index: Int) -> Double { 5 + 1.95 * Double(index) }
    /// When everything begins to gather.
    static var gathering: Double { start(of: clips.count) + 0.1 }

    struct Card: Equatable, Sendable {
        /// From the middle, to the right and down.
        var across = 0.0
        var down = 0.0
        var scale = 1.0
        /// Degrees around the upright axis.
        var turn = 0.0
        var blur = 0.0
        var opacity = 1.0
    }

    struct Icon: Equatable, Sendable {
        /// From the middle, to the right and down.
        var across = 0.0
        var down = 0.0
        var size = iconSize
        var opacity = 1.0
    }

    struct Words: Equatable, Sendable {
        /// nil for the app's name.
        let clip: Int?
        let rise: Double
        let opacity: Double
    }

    // MARK: Parts

    /// The stretch of "hello" that is written; nil before it and after it.
    static func hello(at time: Double) -> ClosedRange<Double>? {
        let written = ease(time, 0.4, 2.5)
        let gathered = ease(time, 2.7, 3.45)
        return written > 0 && gathered < 1 ? gathered...max(written, gathered) : nil
    }

    /// The icon grows out of the place where the pen stopped, makes room for the recordings and
    /// comes back at the end.
    static func icon(at time: Double, pen: (x: Double, y: Double)) -> Icon? {
        // Once the recordings are small enough not to be behind it.
        if time >= gathering + 0.55 {
            let grown = settle(time - gathering - 0.55, speed: 9)
            return Icon(size: iconSize * grown, opacity: min(grown * 3, 1))
        }
        guard time > 3.3, time < start(of: 0) + 0.6 else { return nil }
        let grown = settle(time - 3.3, speed: 7)
        let leaves = ease(time, start(of: 0) - 0.15, start(of: 0) + 0.5)
        return Icon(
            across: pen.x * (1 - grown), down: pen.y * (1 - grown),
            size: iconSize * grown * (1 - 0.5 * leaves), opacity: min(grown * 4, 1) * (1 - leaves))
    }

    static func card(_ index: Int, at time: Double) -> Card? {
        let begins = start(of: index)
        guard time >= begins, clips.indices.contains(index) else { return nil }
        // They come from the right and the left in turn, and leave to the other side.
        let side = index.isMultiple(of: 2) ? 1.0 : -1
        let away = 1 - settle(time - begins, speed: 5.5)
        var card = Card(
            across: side * 900 * away, scale: 1 + 0.02 * (time - begins) + 0.12 * away,
            turn: side * (-40 * away - 7 + 3 * (time - begins)), blur: 12 * away, opacity: min((time - begins) * 5, 1))
        // Every one but the last makes room for the next.
        if index < clips.count - 1 {
            let next = settle(time - start(of: index + 1), speed: 5)
            let place = (x: -side * 545, y: index < 2 ? -120.0 : 130)
            card.across += (place.x - card.across) * next
            card.down = place.y * next
            card.scale += (0.3 - card.scale) * next
            card.turn += (side * 24 - card.turn) * next
            card.opacity *= 1 - 0.25 * next
        }
        let gathered = ease(time, gathering + 0.05 * Double(index), gathering + 0.75 + 0.05 * Double(index))
        guard gathered < 1 else { return nil }
        card.across *= 1 - gathered
        card.down *= 1 - gathered
        card.turn *= 1 - gathered
        card.scale *= 1 - 0.92 * gathered
        card.blur += 6 * gathered
        card.opacity *= 1 - ease(gathered, 0.7, 1)
        return card
    }

    static func words(at time: Double) -> Words? {
        let title = (clip: Int?.none, begins: 3.8, ends: start(of: 0))
        let phrases = clips.indices.map { index in
            (
                clip: Int?.some(index), begins: start(of: index) + 0.2,
                ends: index == clips.count - 1 ? gathering : start(of: index + 1)
            )
        }
        guard let line = ([title] + phrases).first(where: { $0.begins...($0.ends + 0.18) ~= time }) else { return nil }
        let comes = settle(time - line.begins, speed: 9)
        let leaves = ease(time, line.ends, line.ends + 0.18)
        return Words(clip: line.clip, rise: 18 * (1 - comes) - 10 * leaves, opacity: comes * (1 - leaves))
    }

    /// How bright the light right behind the recordings is, between an icon's and a recording's.
    static func closeLight(at time: Double) -> Double {
        let icon = 0.06 * ease(time, 0.2, 1.4)
        return icon + 0.24 * (ease(time, start(of: 0), start(of: 0) + 0.8) - ease(time, gathering, gathering + 0.7))
    }

    // MARK: Curves

    /// 0 before `from`, 1 after `to`, smooth at both ends.
    static func ease(_ time: Double, _ from: Double, _ to: Double) -> Double {
        let share = min(max((time - from) / (to - from), 0), 1)
        return share * share * (3 - 2 * share)
    }

    /// Goes to 1 like a spring that does not swing over.
    static func settle(_ time: Double, speed: Double) -> Double {
        time <= 0 ? 0 : 1 - (1 + speed * time) * exp(-speed * time)
    }
}
