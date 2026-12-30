// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// How an icon lies under the pointer: -1 at its left or top edge, 1 at the right or bottom.
struct TourTiltPose: Equatable {
    var horizontal = 0.0
    var vertical = 0.0

    static let flat = TourTiltPose()

    init() {}

    init(pointer: CGPoint, in size: CGSize) {
        func share(_ position: CGFloat, of length: CGFloat) -> Double {
            length > 0 ? min(max(position / length * 2 - 1, -1), 1) : 0
        }
        horizontal = share(pointer.x, of: size.width)
        vertical = share(pointer.y, of: size.height)
    }

    /// The light falls on the side that comes up, across from the pointer.
    var light: UnitPoint { UnitPoint(x: 0.5 - horizontal * 0.4, y: 0.5 - vertical * 0.4) }
}

/// An icon that turns toward the pointer like the plugin cards (`glassTilt`), without their card.
struct TourIconTilt<Icon: View>: View {
    let size: CGFloat
    @ViewBuilder let icon: Icon

    /// More than a card's 4 degrees: an icon is much smaller.
    private static var degrees: Double { 17 }

    @State private var pointer: CGPoint?
    @State private var area = CGSize.zero
    @Environment(\.glassScriptedPointer) private var scripted
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let point = scripted.map { CGPoint(x: $0.x * area.width, y: $0.y * area.height) } ?? pointer
        let pose = point.map { TourTiltPose(pointer: $0, in: area) } ?? .flat
        let turn = reduceMotion ? .flat : pose
        icon
            .frame(width: size, height: size)
            .overlay {
                RadialGradient(
                    colors: [.white.opacity(0.4), .clear], center: pose.light, startRadius: 0, endRadius: size * 0.7
                )
                .mask { icon }
                .opacity(point == nil ? 0 : 1)
                .allowsHitTesting(false)
            }
            // A turned view is cut off at its frame, and with it the glow some marks have.
            .padding(size * 0.4)
            .rotation3DEffect(.degrees(turn.horizontal * Self.degrees), axis: (0, 1, 0), perspective: 0.5)
            .rotation3DEffect(.degrees(-turn.vertical * Self.degrees), axis: (1, 0, 0), perspective: 0.5)
            .padding(-size * 0.4)
            // Close behind the pointer, flat again soon after it leaves, no bounce: as on the cards.
            .animation(.easeOut(duration: point == nil ? 0.2 : 0.08), value: pose)
            .animation(.easeOut(duration: 0.2), value: point == nil)
            .padding(size * 0.16)
            // Read on the flat frame: on the turned one the edge would flicker in and out.
            .contentShape(.rect)
            .onGeometryChange(for: CGSize.self, of: \.size) { area = $0 }
            .onContinuousHover { phase in
                if case .active(let location) = phase { pointer = location } else { pointer = nil }
            }
            .padding(-size * 0.16)
    }
}
