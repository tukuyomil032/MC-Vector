// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import CoreGraphics
import Testing

@testable import GlassKit

@MainActor
struct GlassBarCustomizeTests {
    private func frame(_ left: CGFloat, _ width: CGFloat, spacer: Bool = false, target: Bool = true) -> GlassBarFrame {
        GlassBarFrame(rect: CGRect(x: left, y: 0, width: width, height: 30), isSpacer: spacer, isDropTarget: target)
    }

    @Test func dragLifecyclePostsEndAndAdvancesLandingCount() {
        let drag = GlassBarDrag.shared
        drag.end()
        let before = drag.landing.count
        // queue: nil runs the observer synchronously on the posting (main) thread.
        nonisolated(unsafe) var endings = 0
        let observer = NotificationCenter.default.addObserver(forName: GlassBarDrag.didEnd, object: nil, queue: nil) {
            _ in endings += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        _ = drag.begin("refresh")
        #expect(drag.id == "refresh")
        drag.landed("refresh")
        #expect(drag.landing.id == "refresh")
        #expect(drag.landing.count == before + 1)
        drag.end()
        #expect(drag.id == nil)
        #expect(endings == 1)
    }

    @Test func setLandingRecordsEveryButtonInOrder() {
        let drag = GlassBarDrag.shared
        let before = drag.landing.count
        drag.landed(["a", "b", "c"])
        #expect(drag.landing.count == before + 1)
        #expect(drag.landing.ids == ["a", "b", "c"])
    }

    @Test func magnetHoldsTargetTowardPointerOnlyWhenOnto() {
        let frames = ["target": frame(10, 100), "gap": frame(120, 8, spacer: true), "drag": frame(110, 38)]
        let onto = GlassBarHover(dragged: "drag", target: "target", placement: .onto)
        let pull = GlassBarDrop.Delegate.magnet(for: onto, pointer: CGPoint(x: 70, y: 20), frames: frames)
        #expect(pull == GlassScriptedPress(id: "target", drag: CGSize(width: 10, height: 5)))
        // Something the bar does not show (a default set) pulls nothing.
        let set = GlassBarHover(dragged: "set", target: "target", placement: .onto)
        #expect(GlassBarDrop.Delegate.magnet(for: set, pointer: .zero, frames: frames) == nil)
        let before = GlassBarHover(dragged: "drag", target: "target", placement: .before)
        #expect(GlassBarDrop.Delegate.magnet(for: before, pointer: .zero, frames: frames) == nil)
        let spacer = GlassBarHover(dragged: "drag", target: "gap", placement: .onto)
        #expect(GlassBarDrop.Delegate.magnet(for: spacer, pointer: .zero, frames: frames) == nil)
        #expect(GlassBarDrop.Delegate.magnet(for: nil, pointer: .zero, frames: frames) == nil)
    }

    @Test func endingDragReleasesMagnet() {
        let drag = GlassBarDrag.shared
        _ = drag.begin("x")
        drag.attract(GlassScriptedPress(id: "target"))
        #expect(drag.magnet?.id == "target")
        drag.end()
        #expect(drag.magnet == nil)
    }

    @Test func buttonZonesResolveBeforeOntoAndAfter() {
        let frames = ["target": frame(10, 100)]
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 39, frames: frames)?.placement == .before)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 40, frames: frames)?.placement == .onto)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 80, frames: frames)?.placement == .onto)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 81, frames: frames)?.placement == .after)
    }

    @Test func spacerInflatesItsReachAndWinsAnOverlap() {
        let frames = ["button": frame(0, 20), "space": frame(20, 8, spacer: true)]
        let hover = GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 18, frames: frames)
        #expect(hover?.target == "space")
        #expect(hover?.placement == .before)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 24, frames: frames)?.placement == .alone)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 30, frames: frames)?.placement == .after)
    }

    @Test func resolverIgnoresDraggedNonTargetsAndGaps() {
        let frames = ["drag": frame(0, 20), "disabled": frame(30, 20, target: false)]
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 10, frames: frames) == nil)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 40, frames: frames) == nil)
        #expect(GlassBarDrop.Delegate.resolveHover(dragged: "drag", pointerX: 25, frames: frames) == nil)
    }
}
