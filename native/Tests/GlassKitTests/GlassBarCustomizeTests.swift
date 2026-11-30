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
