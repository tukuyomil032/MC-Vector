// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassButtonStyleTests {
    @Test func paddingForEveryControlSize() {
        let cases: [(ControlSize, CGFloat, CGFloat)] = [
            (.mini, 2, 7), (.small, 3, 9), (.regular, 5, 12), (.large, 7, 14), (.extraLarge, 9, 18),
        ]
        for (size, vertical, horizontal) in cases {
            let padding = GlassPressButton.padding(for: size)
            #expect(padding.top == vertical)
            #expect(padding.bottom == vertical)
            #expect(padding.leading == horizontal)
            #expect(padding.trailing == horizontal)
        }
    }
    @Test func paddingGrowsWithControlSize() {
        let sizes: [ControlSize] = [.mini, .small, .regular, .large, .extraLarge]
        for (smaller, larger) in zip(sizes, sizes.dropFirst()) {
            let first = GlassPressButton.padding(for: smaller)
            let second = GlassPressButton.padding(for: larger)
            #expect(first.top < second.top)
            #expect(first.leading < second.leading)
        }
    }
}
