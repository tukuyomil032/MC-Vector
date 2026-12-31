// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI

/// Where the tour's icon goes at the end: the icon on Settings › About, and the window around it.
/// Both are measured from the top left corner of the stage's window.
struct TourLanding: Equatable {
    var icon: CGRect
    var window: CGRect

    func offset(by origin: CGPoint) -> TourLanding {
        TourLanding(
            icon: icon.offsetBy(dx: -origin.x, dy: -origin.y), window: window.offsetBy(dx: -origin.x, dy: -origin.y))
    }

    /// From AppKit's screen coordinates, which count from the bottom left.
    init(icon: CGRect, window: CGRect, stage: CGRect) {
        let flip = { (rect: CGRect) in
            CGRect(
                x: rect.minX - stage.minX, y: stage.maxY - rect.maxY, width: rect.width, height: rect.height)
        }
        self.init(icon: flip(icon), window: flip(window))
    }

    init(icon: CGRect, window: CGRect) {
        (self.icon, self.window) = (icon, window)
    }
}

/// The end of the tour: the icon jumps out of the last page, bounces off the lower corners of the
/// Settings window and lands exactly on the icon there. A pure function of the time.
struct TourEnding: Equatable {
    struct Pose: Equatable {
        var center: CGPoint
        var size: CGFloat
        /// Wider and lower while it is pressed together, the other way round in the air.
        var stretch = CGSize(width: 1, height: 1)
        var lean = 0.0
        /// 0 with the shadow of the tour's page, 1 with that of the page it lands on.
        var landed = 0.0
    }

    /// It ducks before the first jump.
    static let crouch = 0.22
    static let hop = 0.7
    /// How long it stays on the ground between two jumps.
    static let rest = 0.18
    static let settle = 0.34
    static let hops = 3
    /// Before that, the flying icon stands still while it takes the place of the page's.
    static let handOver = 0.1
    static let duration = crouch + hop * Double(hops) + rest * Double(hops - 1) + settle

    /// When it leaves the ground and when it comes down again.
    static let takeoffs = (0..<hops).map { crouch + (hop + rest) * Double($0) }
    static let landings = takeoffs.map { $0 + hop }

    /// How much of the flying icon is there; all of it by the time it moves.
    static func presence(at time: Double) -> Double { min(max(1 + time / handOver, 0), 1) }

    private struct Stop: Equatable {
        var center: CGPoint
        var size: CGFloat
    }

    private let stops: [Stop]

    init(from start: CGPoint, size: CGFloat, to landing: TourLanding) {
        let final = landing.icon.width
        // Most of the way down happens in the first jump, while everybody still looks at it.
        let left = final + (size - final) * 0.35
        let right = final + (size - final) * 0.15
        let inset = min(landing.window.width * 0.14, 130)
        stops = [
            Stop(center: start, size: size),
            Stop(
                center: CGPoint(x: landing.window.minX + inset, y: landing.window.maxY - left * 0.62), size: left),
            Stop(
                center: CGPoint(x: landing.window.maxX - inset, y: landing.window.maxY - right * 0.62), size: right),
            Stop(center: CGPoint(x: landing.icon.midX, y: landing.icon.midY), size: final),
        ]
    }

    func pose(at time: Double) -> Pose {
        guard time > 0 else { return standing(on: 0) }
        if time < Self.crouch { return pressed(on: 0, by: 0.16 * sin(time / Self.crouch * .pi)) }
        var time = time - Self.crouch
        for hop in 0..<Self.hops {
            if time < Self.hop { return flying(from: hop, share: time / Self.hop) }
            time -= Self.hop
            guard hop < Self.hops - 1 else { break }
            if time < Self.rest { return pressed(on: hop + 1, by: 0.24 * sin(time / Self.rest * .pi)) }
            time -= Self.rest
        }
        guard time < Self.settle else { return standing(on: Self.hops) }
        // Gives way, comes up a little too far and is still.
        let share = time / Self.settle
        return pressed(on: Self.hops, by: 0.14 * sin(share * 2 * .pi) * (1 - share))
    }

    private func standing(on stop: Int) -> Pose {
        Pose(center: stops[stop].center, size: stops[stop].size, landed: stop == Self.hops ? 1 : 0)
    }

    /// Pressed together from above: the lower edge stays on the ground.
    private func pressed(on stop: Int, by amount: Double) -> Pose {
        var pose = standing(on: stop)
        pose.stretch = CGSize(width: 1 + amount * 0.7, height: 1 - amount)
        pose.center.y += pose.size * amount / 2
        return pose
    }

    /// Up and down under the same gravity, whatever the difference in height between the two ends.
    private func flying(from stop: Int, share: Double) -> Pose {
        let (from, to) = (stops[stop], stops[stop + 1])
        let highest = min(from.center.y, to.center.y)
        // Not through the menu bar, as long as neither end is up there itself.
        let apex = min(max(highest - 90, to.size * 0.6), highest - 24)
        let (rise, fall) = (from.center.y - apex, to.center.y - apex)
        let turn = sqrt(rise) / (sqrt(rise) + sqrt(fall))
        let fromTurn = share < turn ? (1 - share / turn) : (share - turn) / (1 - turn)
        let speed = pow(sin(share * 2 * .pi), 2)
        let smooth = share * share * (3 - 2 * share)
        let way: Double = to.center.x >= from.center.x ? 1 : -1
        return Pose(
            center: CGPoint(
                x: from.center.x + (to.center.x - from.center.x) * share,
                y: apex + (share < turn ? rise : fall) * fromTurn * fromTurn),
            size: from.size + (to.size - from.size) * smooth,
            stretch: CGSize(width: 1 - 0.07 * speed, height: 1 + 0.1 * speed),
            lean: 9 * way * sin(share * .pi), landed: stop + 1 == Self.hops ? smooth : 0)
    }
}

/// The app's icon on its way out of the tour.
struct TourFlyingIcon: View {
    let ending: TourEnding
    let start: Date

    var body: some View {
        TimelineView(.animation) { context in
            let time = context.date.timeIntervalSince(start)
            let pose = ending.pose(at: time)
            let far = 1 - pose.landed
            TourItemView(item: .appIcon, size: pose.size)
                .scaleEffect(x: pose.stretch.width, y: pose.stretch.height)
                .rotationEffect(.degrees(pose.lean))
                // Ends as the shadow the icon on the About page has.
                .shadow(color: .black.opacity(0.2 + 0.25 * far), radius: 8 + 22 * far, y: 3 + 17 * far)
                .position(pose.center)
                // Comes in over the page's icon, which is the same picture in the same place.
                .opacity(TourEnding.presence(at: time))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Tells the tour where the About page's icon is on the screen.
struct TourLandingAnchor: NSViewRepresentable {
    let onboarding: OnboardingCoordinator

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        onboarding.landingView = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) { onboarding.landingView = view }
}
