// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AppKit
import Testing

@testable import AIAssistantUI

@MainActor
struct AssistantMarkTests {
    @Test func theMarkUsesOneOfTheKnownSymbols() {
        #expect(["apple.intelligence", "sparkles"].contains(AssistantMark.symbolName))
    }

    @Test func theChosenSymbolExistsOnThisSystem() {
        #expect(NSImage(systemSymbolName: AssistantMark.symbolName, accessibilityDescription: nil) != nil)
    }

    @Test func macOS151AndLaterShowTheAppleIntelligenceSymbol() {
        let hasSymbol = ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: 15, minorVersion: 1, patchVersion: 0))
        #expect((AssistantMark.symbolName == "apple.intelligence") == hasSymbol)
    }
}
