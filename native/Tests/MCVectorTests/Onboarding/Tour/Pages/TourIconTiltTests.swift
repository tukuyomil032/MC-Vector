// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("The tilt of the tour's icons")
struct TourIconTiltTests {
    private let size = CGSize(width: 100, height: 100)

    @Test("The middle leaves the icon flat, the edges turn it fully")
    func follows() {
        #expect(TourTiltPose(pointer: CGPoint(x: 50, y: 50), in: size) == .flat)
        let corner = TourTiltPose(pointer: CGPoint(x: 100, y: 0), in: size)
        #expect(corner.horizontal == 1 && corner.vertical == -1)
    }

    @Test("A pointer outside, or an icon without a size yet, turns it no further")
    func isLimited() {
        #expect(TourTiltPose(pointer: CGPoint(x: 400, y: 50), in: size).horizontal == 1)
        #expect(TourTiltPose(pointer: CGPoint(x: 10, y: 10), in: .zero) == .flat)
    }

    @Test("The light is across from the pointer")
    func light() {
        let pose = TourTiltPose(pointer: .zero, in: size)
        #expect(pose.light.x > 0.5 && pose.light.y > 0.5)
    }
}
