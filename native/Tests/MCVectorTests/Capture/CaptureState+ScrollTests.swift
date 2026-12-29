// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import Foundation
    import Testing

    @testable import MCVector

    @Suite struct ScrollTraceTests {
        private func trace(_ frames: (width: CGFloat, content: CGFloat, bar: Bool)...) -> ScrollTrace {
            ScrollTrace(
                samples: frames.map {
                    ScrollSample(
                        visible: CGSize(width: $0.width, height: 700),
                        content: CGSize(width: $0.width, height: $0.content), showsScroller: $0.bar)
                })
        }

        @Test func theWaverOfAMovingScreenIsNotASidewaysMove() {
            #expect(!trace((979.6, 700, false), (979.4, 700, false), (980, 700, false)).movedSideways)
            #expect(!ScrollTrace().movedSideways)
        }

        @Test func theWidthOfAScrollBarIsASidewaysMove() {
            #expect(trace((963, 700, true), (980, 700, false)).movedSideways)
        }

        @Test func contentThatFitsInTheEndMustNotHaveOverflowed() {
            #expect(trace((980, 900, false), (980, 700, false)).flashed)
            #expect(trace((980, 700, true), (980, 700, false)).flashed)
            #expect(!trace((980, 700.4, false), (980, 700, false)).flashed)
        }

        @Test func longContentMayShowItsScrollBar() {
            #expect(!trace((963, 1_056, true), (963, 1_056, true)).flashed)
        }
    }
#endif
