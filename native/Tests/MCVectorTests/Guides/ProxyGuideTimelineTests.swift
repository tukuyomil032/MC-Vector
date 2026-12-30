// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("ProxyGuideTimeline")
struct ProxyGuideTimelineTests {
    /// Each scene starts where the one before it ended, so Next does not make the drawing jump.
    @Test(arguments: zip(ProxyGuideScene.allCases, ProxyGuideScene.allCases.dropFirst()))
    func aSceneContinuesTheOneBefore(before: ProxyGuideScene, after: ProxyGuideScene) {
        let end = ProxyGuideTimeline.frame(before, at: before.duration)
        let start = ProxyGuideTimeline.frame(after, at: 0)
        #expect(end.players == start.players)
        #expect(end.servers == start.servers)
        #expect(end.entranceLine == start.entranceLine)
        #expect(end.serverLines == start.serverLines)
        #expect(end.settingsFile == start.settingsFile)
        #expect(end.secretFile == start.secretFile)
        #expect(end.detour * end.detourOpacity == start.detour * start.detourOpacity)
        #expect(end.refusal == start.refusal)
        #expect(end.player == nil || end.playerOpacity == 0)
    }

    /// The refused way of the scene before must not come back with every repeat.
    @Test func aRepeatStartsWithoutTheSceneBefore() {
        let start = ProxyGuideTimeline.frame(.join, at: ProxyGuideScene.join.repeatStart)
        #expect(start.detourOpacity == 0)
        #expect(start.refusal == 0)
        #expect(start.settingsFile == 0)
        let entrance = ProxyGuideTimeline.frame(.entrance, at: ProxyGuideScene.entrance.repeatStart)
        #expect(entrance.entranceLine == 0)
        #expect(entrance.jar == 0)
    }

    @Test(arguments: ProxyGuideScene.allCases)
    func nothingMovesAfterTheEnd(scene: ProxyGuideScene) {
        let end = ProxyGuideTimeline.frame(scene, at: scene.duration)
        #expect(ProxyGuideTimeline.frame(scene, at: scene.duration + 10) == end)
        #expect(scene.stillTime <= scene.duration)
    }

    @Test(arguments: ProxyGuideScene.allCases)
    func theLinesFollowInOrder(scene: ProxyGuideScene) {
        #expect(scene.lineStarts == scene.lineStarts.sorted())
        let seen = stride(from: 0, to: scene.duration, by: 0.05).compactMap { scene.activeLine(at: $0) }
        #expect(Set(seen) == [0, 1, 2])
        #expect(scene.activeLine(at: scene.duration) == nil)
    }

    @Test func aPlayerVisitsBothServersThroughTheProxy() {
        let routes = stride(from: 0, through: 5.6, by: 0.02).compactMap {
            ProxyGuideTimeline.frame(.join, at: $0).player
        }
        #expect(routes.first == .toProxy(0))
        #expect(routes.contains(.toServer(0, 1)))
        #expect(routes.last == .toServer(1, 1))
        // No step longer than a player walks in one frame.
        let points = routes.map(ProxyGuideLayout.position(of:)).filter { $0.x < 305 || $0.x > 495 }
        for (from, to) in zip(points, points.dropFirst()) where (from.x < 400) == (to.x < 400) {
            #expect(hypot(to.x - from.x, to.y - from.y) < 25)
        }
    }

    @Test func theDetourStopsShortOfTheServer() {
        let edge = ProxyGuideLayout.servers[1].x - ProxyGuideLayout.serverSize.width / 2
        #expect(ProxyGuideLayout.detour.end.x < edge)
        #expect(ProxyGuideLayout.detour.point(at: 1) == ProxyGuideLayout.detour.end)
    }
}
