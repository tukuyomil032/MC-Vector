// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import Foundation
import Testing

@testable import AIAssistantUI

@MainActor
struct AssistantGlassStyleTests {
    private static let isMacOS26 = ProcessInfo.processInfo.isOperatingSystemAtLeast(
        OperatingSystemVersion(majorVersion: 26, minorVersion: 0, patchVersion: 0))

    @Test func theDefaultStyleDoesNotForceTheFallback() {
        let style = AssistantGlassStyle.droppy
        #expect(style.provider == nil)
        #expect(style.forcesFallback == false)
    }

    @Test func forcingTheFallbackTurnsLiquidGlassOff() {
        #expect(AssistantGlassStyle(forcesFallback: true).usesLiquidGlass == false)
    }

    @Test func withoutForcingLiquidGlassFollowsTheSystem() {
        #expect(AssistantGlassStyle().usesLiquidGlass == Self.isMacOS26)
    }
}
