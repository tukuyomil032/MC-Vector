// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

@Suite("Held glass shape")
struct GlassStretchShapeTests {
    /// A wide group (four buttons), a round button, and a long search field.
    static let sizes = [CGSize(width: 170, height: 30), CGSize(width: 34, height: 30), CGSize(width: 240, height: 34)]
    static let drags: [CGSize] = [
        CGSize(width: 200, height: 0), CGSize(width: -200, height: 0), CGSize(width: 600, height: 40),
        CGSize(width: 0, height: 120), .zero,
    ]

    @Test(arguments: sizes)
    func sidesNeverReachTheNeighbors(size: CGSize) {
        for drag in Self.drags {
            let held = GlassStretchShape.held(size: size, drag: drag)
            // Neighbors sit groupGap away; keep at least 2 pt between the glass.
            #expect(held.leading <= GlassTuning.groupGap - 2)
            #expect(held.trailing <= GlassTuning.groupGap - 2)
        }
    }

    @Test(arguments: sizes)
    func contentsStayOnTheGlassCenter(size: CGSize) {
        for drag in Self.drags {
            let held = GlassStretchShape.held(size: size, drag: drag)
            let rest = CGRect(origin: .zero, size: size)
            let glass = held.applied(to: rest)
            #expect(abs(glass.midX - (rest.midX + held.contentShift.width)) < 0.001)
            #expect(abs(glass.midY - (rest.midY + held.contentShift.height)) < 0.001)
        }
    }

    @Test func aWideGroupStretchesNoFurtherThanARoundButton() {
        let stretch = GlassStretchShape.stretch(CGSize(width: 200, height: 0), height: 30)
        let reverse = GlassStretchShape.stretch(CGSize(width: -200, height: 0), height: 30)
        #expect(stretch.width > 0)
        #expect(stretch.width < 30 * GlassTuning.stretchShare)
        #expect(stretch.width == -reverse.width)
        #expect(stretch.height == 0)
    }

    @Test func itReachesTowardTheDrag() {
        let held = GlassStretchShape.held(size: CGSize(width: 170, height: 30), drag: CGSize(width: 120, height: 0))
        #expect(held.trailing > held.leading)
        #expect(held.contentShift.width > 0)
    }

    @Test func appliedBoundsStayWithinTheSideReachForAnExtremeDrag() {
        let rest = CGRect(x: 20, y: 10, width: 170, height: 30)
        let held = GlassStretchShape.held(size: rest.size, drag: CGSize(width: 10_000, height: 0))
        let applied = held.applied(to: rest)
        #expect(applied.minX >= rest.minX - GlassTuning.sideReach)
        #expect(applied.maxX <= rest.maxX + GlassTuning.sideReach)
        #expect(applied.width >= rest.width)
    }

    @Test(arguments: sizes)
    func aZeroLimitKeepsThatEdgeInside(size: CGSize) {
        let limits = GlassStretchLimits(top: 0, leading: 0, bottom: 1, trailing: 0)
        for drag in Self.drags {
            let held = GlassStretchShape.held(size: size, drag: drag, limits: limits)
            #expect(held.leading <= 0)
            #expect(held.trailing <= 0)
            #expect(held.top <= 0)
            #expect(held.bottom <= 1)
        }
    }

    @Test func textFieldsOnlySwell() {
        let held = GlassStretchShape.held(
            size: CGSize(width: 240, height: 34), drag: CGSize(width: 200, height: 30), stretches: false)
        #expect(held.leading == held.trailing)
        #expect(held.top == held.bottom)
        #expect(held.contentShift == .zero)
    }
}
