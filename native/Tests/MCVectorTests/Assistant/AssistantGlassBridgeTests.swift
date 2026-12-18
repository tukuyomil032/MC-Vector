// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantUI
import GlassKit
import SwiftUI
import Testing

@testable import MCVector

@MainActor
struct AssistantGlassBridgeTests {
    @Test func theMacOS15LookForcesTheAssistantFallback() {
        let style = AssistantGlassStyle.droppy.following(GlassAppearance(forcesFallback: true))
        #expect(style.forcesFallback)
        #expect(style.usesLiquidGlass == false)
    }

    @Test func theSystemLookLeavesTheAssistantAlone() {
        let style = AssistantGlassStyle(forcesFallback: true).following(GlassAppearance())
        #expect(style.forcesFallback == false)
    }

    @Test func aHostProviderIsKept() {
        let style = AssistantGlassStyle(provider: StubProvider()).following(GlassAppearance(forcesFallback: true))
        #expect(style.provider is StubProvider)
    }
}

@MainActor
private struct StubProvider: AssistantGlassProvider {
    func surface(_ content: AnyView, _ request: AssistantGlassRequest) -> AnyView { content }
    func button(_ content: AnyView, prominent: Bool) -> AnyView { content }
    func group(spacing: CGFloat, _ content: AnyView) -> AnyView { content }
}
