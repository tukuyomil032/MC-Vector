// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Observation

/// Which page of the tour is on screen, and which way the last step went.
@MainActor
@Observable
final class TourFlow {
    private(set) var page: TourPage
    private(set) var movesForward = true
    /// What travels to the page that comes in.
    private(set) var carried: TourItem?
    /// Counts the steps, so that each one can start its animation.
    private(set) var steps = 0

    /// Kept here because the stage builds its windows again when a screen comes or goes; the
    /// film would start over.
    var filmIsOver = false
    let hasServers: Bool

    /// The tour is over: everything but the icon goes.
    private(set) var isLeaving = false
    /// Where the icon jumps to, and since when. Without it the tour only fades.
    private(set) var landing: TourLanding?
    private(set) var flightStart = Date.distantPast

    func leave() { isLeaving = true }

    func fly(to landing: TourLanding, at start: Date = .now) {
        isLeaving = true
        flightStart = start + TourEnding.handOver
        self.landing = landing
    }

    init(page: TourPage = .welcome, hasServers: Bool = false) {
        self.page = page
        self.hasServers = hasServers
    }

    /// The explanation under the headline. Whoever has servers is not told to add the first one.
    var textKey: String { page == .ready && hasServers ? "onboarding.tour.ready.textWithServers" : page.textKey }

    func canGoBack(hasAI: Bool) -> Bool { neighbor(-1, hasAI: hasAI) != nil }
    var isLast: Bool { page == TourPage.allCases.last }

    /// Goes to the next page; false on the last one.
    @discardableResult
    func advance(hasAI: Bool) -> Bool { move(1, hasAI: hasAI) }

    @discardableResult
    func goBack(hasAI: Bool) -> Bool { move(-1, hasAI: hasAI) }

    private func move(_ step: Int, hasAI: Bool) -> Bool {
        guard let target = neighbor(step, hasAI: hasAI) else { return false }
        movesForward = step > 0
        carried = TourItem.between(page, target)
        page = target
        steps += 1
        return true
    }

    private func neighbor(_ step: Int, hasAI: Bool) -> TourPage? {
        let pages = TourPage.shown(hasAI: hasAI)
        // The page itself may have left the list: the last AI was switched off somewhere else.
        guard let index = pages.firstIndex(of: page) else { return step > 0 ? .ready : .providers }
        return pages.indices.contains(index + step) ? pages[index + step] : nil
    }
}
