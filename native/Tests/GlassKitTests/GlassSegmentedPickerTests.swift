// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassSegmentedPickerTests {
    @Test func iconOnlyPickerHidesTitlesButKeepsTheThumbIdentity() {
        let picker = GlassSegmentedPicker(
            ["grid", "list"], selection: .constant("grid"), title: { $0 }, symbol: { $0 }, showsTitles: false)
        #expect(!picker.showsTitles)
        #expect(GlassSegmentedPicker<String>.thumb == "GlassSegmentedPicker.thumb")
    }

    @Test func titleOnlyPickerAlwaysShowsTitles() {
        let picker = GlassSegmentedPicker([1, 2], selection: .constant(1), title: { "\($0)" }, showsTitles: false)
        #expect(picker.showsTitles)
    }

    @Test func limitsClampToTheDefaultTrackBounds() {
        let picker = GlassSegmentedPicker([1, 2], selection: .constant(1), title: { "\($0)" })
        let limits = picker.limits(for: CGRect(x: 10, y: 5, width: 30, height: 20))
        #expect(limits == GlassStretchLimits(top: 6, leading: 11, bottom: 0, trailing: 0))
    }

    @Test func originFrameKeepsOnePointInsideTheDefaultTrack() {
        let picker = GlassSegmentedPicker([1], selection: .constant(1), title: { "\($0)" })
        #expect(picker.limits(for: .zero) == GlassStretchLimits(top: 1, leading: 1, bottom: 1, trailing: 1))
    }
}
