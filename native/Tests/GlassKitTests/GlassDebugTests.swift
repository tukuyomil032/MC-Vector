// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import GlassKit

@Suite(.serialized)
struct GlassDebugTests {
    @Test func rectUsesOneDecimalBoundsFormat() {
        #expect(GlassDebug.rect(CGRect(x: 1.25, y: -2.5, width: 3.25, height: 4.5)) == "x=1.2…4.5 y=-2.5…2.0")
    }

    @Test func logDoesNotEvaluateMessageWithoutASink() {
        let previous = GlassDebug.sink
        defer { GlassDebug.sink = previous }
        GlassDebug.sink = nil
        var evaluated = false
        GlassDebug.log(
            "test",
            {
                evaluated = true
                return "message"
            }())
        #expect(!evaluated)
    }

    @Test func logSendsTagAndMessageToSink() {
        let previous = GlassDebug.sink
        defer { GlassDebug.sink = previous }
        var line = ""
        GlassDebug.sink = { line = $0 }
        GlassDebug.log("glass.test", "hello")
        #expect(line.contains("glass.test hello"))
    }
}
