// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Foundation

/// The five scenes of the proxy guide, in order.
enum ProxyGuideScene: Int, CaseIterable, Identifiable, Sendable {
    case overview, entrance, connect, protect, join

    var id: Int { rawValue }

    /// Seconds the drawing moves before it rests.
    var duration: Double {
        switch self {
        case .overview: 5.2
        case .entrance: 4.4
        case .connect: 3.4
        case .protect: 4.2
        case .join: 5.6
        }
    }

    /// Where a repeat starts: what the scene before left behind is gone by then.
    var repeatStart: Double {
        switch self {
        case .overview, .protect: 0
        case .entrance, .connect: 0.4
        case .join: 0.3
        }
    }

    /// The moment that explains the scene best, for a still picture.
    var stillTime: Double {
        switch self {
        case .overview: 2.7
        case .entrance: 4.4
        case .connect: 3.4
        case .protect: 4.2
        case .join: 4.8
        }
    }
}

extension ProxyGuideScene {
    /// When the drawing gets to each line of the scene's words.
    var lineStarts: [Double] {
        switch self {
        case .overview: [0.3, 3.2, 4.8]
        case .entrance: [0, 1.1, 2.2]
        case .connect: [0, 1.5, 2.6]
        case .protect: [0, 0.4, 1.9]
        case .join: [0, 1.1, 3.5]
        }
    }

    /// The line the drawing is on; nil once it rests.
    func activeLine(at time: Double) -> Int? {
        guard time < duration else { return nil }
        return lineStarts.lastIndex { $0 <= time }
    }
}

/// What the drawing shows at one moment. Every value runs from 0 to 1.
struct ProxyGuideFrame: Equatable, Sendable {
    var players = 1.0
    var servers = 1.0
    /// The line from the players to the proxy.
    var entranceLine = 0.0
    /// The lines from the proxy to each server.
    var serverLines = [0.0, 0.0]
    /// `server.jar` on its way into the proxy; gone at 1.
    var jar = 0.0
    /// The files the first start leaves in the proxy.
    var settingsFile = 0.0
    var secretFile = 0.0
    /// The servers' ports turning from the old to the new one.
    var ports = [0.0, 0.0]
    /// The secret on its way from the proxy to each server; a lock at 1.
    var secrets = [0.0, 0.0]
    /// The attempt to reach a server around the proxy, and its refusal.
    var detour = 0.0
    var detourOpacity = 1.0
    var refusal = 0.0
    /// Where the player is; nil while no one is moving.
    var player: ProxyGuideRoute?
    var playerOpacity = 1.0
}

/// A place on the way of a player.
enum ProxyGuideRoute: Equatable, Sendable {
    case toProxy(Double)
    case toServer(Int, Double)
}

/// The drawing as a function of time, so that playing, scrubbing, stills and tests agree.
enum ProxyGuideTimeline {
    static func frame(_ scene: ProxyGuideScene, at time: Double) -> ProxyGuideFrame {
        switch scene {
        case .overview: overview(time)
        case .entrance: entrance(time)
        case .connect: connect(time)
        case .protect: protect(time)
        case .join: join(time)
        }
    }

    /// 0 before `start`, 1 after `end`, and eased at both ends in between.
    static func ease(_ time: Double, _ start: Double, _ end: Double) -> Double {
        let part = min(max((time - start) / (end - start), 0), 1)
        return part * part * (3 - 2 * part)
    }

    private static func overview(_ time: Double) -> ProxyGuideFrame {
        var frame = ProxyGuideFrame()
        frame.entranceLine = ease(time, 0.3, 0.9)
        frame.serverLines = [ease(time, 0.9, 1.5), ease(time, 1.1, 1.7)]
        frame.player = visit(time - 1.8, stay: 0.3)
        // Gone before the next scene, which has no player.
        frame.playerOpacity = 1 - ease(time, 4.8, 5.2)
        return frame
    }

    private static func entrance(_ time: Double) -> ProxyGuideFrame {
        var frame = ProxyGuideFrame()
        // Only the proxy matters here; the rest steps back.
        let away = ease(time, 0, 0.4)
        frame.players = 1 - 0.75 * away
        frame.servers = 1 - 0.75 * away
        frame.entranceLine = 1 - away
        frame.serverLines = [1 - away, 1 - away]
        frame.jar = ease(time, 1.1, 2.0)
        frame.settingsFile = ease(time, 2.6, 3.3)
        frame.secretFile = ease(time, 3.1, 3.8)
        return frame
    }

    private static func connect(_ time: Double) -> ProxyGuideFrame {
        var frame = ProxyGuideFrame()
        let back = ease(time, 0, 0.4)
        frame.players = 0.25
        frame.servers = 0.25 + 0.75 * back
        frame.jar = 1
        frame.settingsFile = 1
        frame.secretFile = 1
        frame.ports = [ease(time, 0.6, 1.1), ease(time, 0.9, 1.4)]
        frame.serverLines = [ease(time, 1.6, 2.4), ease(time, 1.9, 2.7)]
        return frame
    }

    private static func protect(_ time: Double) -> ProxyGuideFrame {
        var frame = ProxyGuideFrame()
        frame.players = 0.25 + 0.75 * ease(time, 1.8, 2.2)
        frame.jar = 1
        frame.settingsFile = 1
        frame.secretFile = 1
        frame.ports = [1, 1]
        frame.serverLines = [1, 1]
        frame.secrets = [ease(time, 0.4, 1.3), ease(time, 0.7, 1.6)]
        frame.detour = ease(time, 2.2, 3.2)
        frame.refusal = ease(time, 3.2, 3.5)
        return frame
    }

    private static func join(_ time: Double) -> ProxyGuideFrame {
        var frame = ProxyGuideFrame()
        let cleared = 1 - ease(time, 0, 0.3)
        frame.jar = 1
        frame.settingsFile = cleared
        frame.secretFile = cleared
        frame.ports = [1, 1]
        frame.serverLines = [1, 1]
        frame.secrets = [1, 1]
        frame.detour = 1
        frame.detourOpacity = cleared
        frame.refusal = cleared
        frame.entranceLine = ease(time, 0.2, 0.7)
        frame.player = visit(time - 1.2, stay: 1)
        return frame
    }

    /// Through the proxy to the first server, a stay, and back through it to the second.
    private static func visit(_ time: Double, stay: Double) -> ProxyGuideRoute? {
        let leaves = 1.4 + stay
        switch time {
        case ..<0: return nil
        case ..<0.6: return .toProxy(ease(time, 0, 0.6))
        case ..<leaves: return .toServer(0, ease(time, 0.6, 1.4))
        case ..<(leaves + 0.6): return .toServer(0, 1 - ease(time, leaves, leaves + 0.6))
        default: return .toServer(1, ease(time, leaves + 0.6, leaves + 1.2))
        }
    }
}

/// Where the parts of the drawing are, in its own 860 × 270 points.
enum ProxyGuideLayout {
    static let size = CGSize(width: 860, height: 270)
    static let players = CGPoint(x: 80, y: 135)
    static let proxy = CGPoint(x: 400, y: 135)
    static let proxySize = CGSize(width: 190, height: 92)
    static let serverSize = CGSize(width: 190, height: 74)
    static let servers = [CGPoint(x: 740, y: 70), CGPoint(x: 740, y: 200)]

    struct Curve: Equatable, Sendable {
        let start: CGPoint
        let control1: CGPoint
        let control2: CGPoint
        let end: CGPoint

        func point(at part: Double) -> CGPoint {
            let rest = 1 - part
            let weights = [rest * rest * rest, 3 * rest * rest * part, 3 * rest * part * part, part * part * part]
            let points = [start, control1, control2, end]
            return zip(weights, points).reduce(.zero) {
                CGPoint(x: $0.x + $1.0 * $1.1.x, y: $0.y + $1.0 * $1.1.y)
            }
        }
    }

    static let entrance = Curve(
        start: CGPoint(x: players.x + 36, y: players.y), control1: CGPoint(x: 180, y: players.y),
        control2: CGPoint(x: 240, y: proxy.y), end: CGPoint(x: proxy.x - proxySize.width / 2, y: proxy.y))

    static func toServer(_ index: Int) -> Curve {
        let start = CGPoint(x: proxy.x + proxySize.width / 2, y: proxy.y)
        let end = CGPoint(x: servers[index].x - serverSize.width / 2, y: servers[index].y)
        return Curve(
            start: start, control1: CGPoint(x: start.x + 80, y: start.y), control2: CGPoint(x: end.x - 80, y: end.y),
            end: end)
    }

    /// Under the proxy to the second server, stopping short of it.
    static let detour = Curve(
        start: CGPoint(x: players.x + 40, y: players.y + 36), control1: CGPoint(x: 200, y: 275),
        control2: CGPoint(x: 460, y: 262), end: CGPoint(x: servers[1].x - serverSize.width / 2 - 26, y: 226))

    static func position(of route: ProxyGuideRoute) -> CGPoint {
        switch route {
        case .toProxy(let part): entrance.point(at: part)
        case .toServer(let index, let part): toServer(index).point(at: part)
        }
    }
}
