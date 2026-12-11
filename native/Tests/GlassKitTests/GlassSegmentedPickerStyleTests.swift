// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassSegmentedPickerStyleTests {
    @Test func glassKitStyleStaysGlassKitWithAndWithoutFallback() {
        #expect(GlassSegmentedPickerStyle.resolved(.glassKit, appearance: GlassAppearance()) == .glassKit)
        #expect(
            GlassSegmentedPickerStyle.resolved(.glassKit, appearance: GlassAppearance(forcesFallback: true))
                == .glassKit)
    }

    @Test func systemStyleResolvesForCurrentAndFallbackAppearances() {
        #expect(GlassSegmentedPickerStyle.resolved(.system, appearance: GlassAppearance()) == .system)
        #expect(
            GlassSegmentedPickerStyle.resolved(.system, appearance: GlassAppearance(forcesFallback: true)) == .glassKit)
    }

    /// In content the system control draws an accent fill and separators; it only gets Liquid
    /// Glass in a window toolbar, where the app uses the system Picker itself.
    @Test func environmentDefaultsToGlassKitStyle() {
        #expect(EnvironmentValues().glassSegmentedPickerStyle == .glassKit)
    }

    @Test func casesKeepStableOrderAndRawValues() {
        #expect(GlassSegmentedPickerStyle.allCases == [.glassKit, .system])
        #expect(GlassSegmentedPickerStyle.glassKit.rawValue == "glassKit")
        #expect(GlassSegmentedPickerStyle.system.rawValue == "system")
    }

    @Test func explicitStyleResolvesToRequestedStyle() {
        let appearance = GlassAppearance()
        #expect(GlassSegmentedPickerStyle.resolved(.glassKit, appearance: appearance) == .glassKit)
        #expect(GlassSegmentedPickerStyle.resolved(.system, appearance: appearance) == .system)
    }
}
