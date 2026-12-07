// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassLiquidBarTests {
    private func slot(_ id: String, width: CGFloat) -> GlassBarSlot {
        GlassBarSlot(id: id, width: width, help: id) { Text(id) }
    }

    @Test func initializerAndLayoutKeyPreserveGroupsAndWidths() {
        let first = slot("search", width: 70.8)
        let second = slot("settings", width: 36)
        let groups = [[first], [], [second]]
        let bar = GlassLiquidBar(groups: groups, universe: ["search", "settings"], height: 40)
        #expect(bar.groups.count == 3)
        #expect(bar.universe == ["search", "settings"])
        #expect(bar.height == 40)
        #expect(bar.layoutKey == [["search@70"], [], ["settings@36"]])
        #expect(GlassLiquidBarLayout.layoutKey(for: [[slot("search", width: 70.1)]]) == [["search@70"]])
    }

    @Test func totalWidthCountsOnlyInterGroupGaps() {
        let groups = [[slot("a", width: 20), slot("b", width: 30)], [slot("c", width: 40)]]
        #expect(GlassLiquidBarLayout.totalWidth(groups: []) == 0)
        #expect(GlassLiquidBarLayout.totalWidth(groups: [[slot("a", width: 20)]]) == 20)
        #expect(GlassLiquidBarLayout.totalWidth(groups: groups) == 98)
    }

    @Test func placementsAndCentersTrackGroupOffsets() {
        let groups = [[slot("a", width: 20), slot("b", width: 30)], [slot("c", width: 40)]]
        let placed = GlassLiquidBarLayout.placements(groups: groups, height: 30, margin: 16)
        #expect(placed["a"] == CGRect(x: 16, y: 16, width: 20, height: 30))
        #expect(placed["b"] == CGRect(x: 36, y: 16, width: 30, height: 30))
        #expect(placed["c"] == CGRect(x: 74, y: 16, width: 40, height: 30))
        #expect(
            GlassLiquidBarLayout.restingCenter("b", groups: groups, height: 30, margin: 16) == CGPoint(x: 51, y: 31))
        #expect(GlassLiquidBarLayout.restingCenter("missing", groups: groups, height: 30, margin: 16) == nil)
    }

    @Test func pressedPlacementUsesHeldShapeOnlyForMatchingId() {
        let groups = [[slot("a", width: 20), slot("b", width: 30)]]
        let rest = GlassLiquidBarLayout.placements(groups: groups, height: 30, margin: 16)
        let held = GlassLiquidBarLayout.placements(
            groups: groups, height: 30, margin: 16, pressedID: "a", drag: CGSize(width: 80, height: 0))
        #expect(held["a"] != rest["a"])
        #expect(held["b"] == rest["b"])
    }

    @Test func meltRectsFollowUniverseAndCollapseMissingOrSpacerItems() {
        let spacer = GlassBarSlot.spacer(id: "space", width: 8, help: "Space")
        let groups = [[slot("a", width: 20), slot("b", width: 30)], [spacer]]
        let placed = GlassLiquidBarLayout.placements(groups: groups, height: 30, margin: 16)
        let rects = GlassLiquidBarLayout.meltRects(
            universe: ["a", "b", "space", "missing"], groups: groups, placed: placed, height: 30, margin: 16)
        #expect(rects[0] == CGRect(x: 16, y: 16, width: 33.5, height: 30))
        #expect(rects[1] == CGRect(x: 22.5, y: 16, width: 43.5, height: 30))
        #expect(rects[2].size == .zero)
        #expect(rects[3].size == .zero)
        #expect(rects[3].origin == CGPoint(x: 66, y: 31))
    }

    @Test(arguments: [(false, false, true), (true, false, false), (false, true, false), (true, true, false)])
    func blurOnlyRunsOutsideEditingAndDragging(editing: Bool, dragging: Bool, expected: Bool) {
        #expect(GlassLiquidBarLayout.shouldBlur(editing: editing, dragging: dragging) == expected)
    }

    @Test(arguments: [(false, false, false), (true, false, true), (false, true, false), (true, true, false)])
    func dissolveOnlyWhenTakenOffWhileCustomizing(editing: Bool, dragging: Bool, expected: Bool) {
        #expect(GlassLiquidBarLayout.dissolves(editing: editing, dragging: dragging) == expected)
    }

    @Test func liftOnlyWhileCustomizingWithMotion() {
        #expect(GlassLiquidBarLayout.lift(editing: true, animates: true) == GlassTuning.editLift)
        #expect(GlassLiquidBarLayout.lift(editing: true, animates: false) == 1)
        #expect(GlassLiquidBarLayout.lift(editing: false, animates: true) == 1)
    }
}
