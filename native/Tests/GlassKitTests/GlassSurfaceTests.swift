// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassSurfaceTests {
    @Test func defaults() {
        let surface = GlassSurface(shape: Capsule())
        #expect(!surface.interactive)
        #expect(surface.tint == nil)
    }
    @Test func explicitOptions() {
        let surface = GlassSurface(shape: Circle(), interactive: true, tint: .red)
        #expect(surface.interactive)
        #expect(surface.tint == .red)
    }
}
