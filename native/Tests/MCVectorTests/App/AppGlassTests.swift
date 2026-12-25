// SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import GlassKit
import SwiftUI
import Testing

@testable import MCVector

@MainActor
struct AppGlassTests {
    @Test(arguments: [false, true])
    func contentsGetTheAppsGlassBehavior(haptics: Bool) {
        let seen = Seen()
        let host = NSHostingView(rootView: Probe(seen: seen).appGlass(haptics: haptics))
        host.frame = NSRect(x: 0, y: 0, width: 10, height: 10)
        host.layoutSubtreeIfNeeded()
        #expect(seen.pressStyle == .system)
        #expect(seen.haptics == haptics)
    }

    private final class Seen {
        var pressStyle: GlassPressStyle?
        var haptics: Bool?
    }

    private struct Probe: View {
        let seen: Seen
        @Environment(\.glassPressStyle) private var pressStyle
        @Environment(\.glassHaptics) private var haptics

        var body: some View {
            seen.pressStyle = pressStyle
            seen.haptics = haptics
            return Color.clear
        }
    }
}
