// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import CoreGraphics
    import Testing

    @testable import MCVector

    @Suite("Film pointer")
    struct FilmPointerTests {
        private let path = FilmPointerPath(from: CGPoint(x: 10, y: 20), to: CGPoint(x: 310, y: 420))

        private func distance(_ one: CGPoint, _ other: CGPoint) -> CGFloat {
            hypot(one.x - other.x, one.y - other.y)
        }

        @Test("It starts and ends exactly where it should, also outside the time given")
        func ends() {
            for share in [-1.0, 0] { #expect(distance(path.point(at: share), path.from) < 0.001) }
            for share in [1.0, 3] { #expect(distance(path.point(at: share), path.to) < 0.001) }
        }

        @Test("It never jumps or turns back on its way")
        func smooth() {
            let points = (0...60).map { path.point(at: Double($0) / 60) }
            let left = points.map { distance($0, path.to) }
            #expect(zip(left, left.dropFirst()).allSatisfy { $0 >= $1 - 0.001 })
            let steps = zip(points, points.dropFirst()).map { distance($0, $1) }
            #expect(steps.max()! < distance(path.from, path.to) / 15)
        }

        @Test("It slows down before it clicks")
        func softStop() {
            let first = distance(path.point(at: 0.4), path.point(at: 0.5))
            let last = distance(path.point(at: 0.9), path.point(at: 1))
            #expect(last < first / 4)
        }
    }
#endif
