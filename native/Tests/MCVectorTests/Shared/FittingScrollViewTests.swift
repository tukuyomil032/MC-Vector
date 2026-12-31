// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import SwiftUI
import Testing

@testable import MCVector

@Suite("FittingScrollView")
@MainActor
struct FittingScrollViewTests {
    @Test func theSizeToFillStaysUnderTheVisibleHeight() {
        #expect(
            FittingScrollView<EmptyView>.fillSize(in: CGSize(width: 980, height: 694.5))
                == CGSize(width: 980, height: 693))
        #expect(FittingScrollView<EmptyView>.fillSize(in: .zero) == .zero)
    }

    @Test func theSecondRowTakesTheRestButKeepsItsMinimum() {
        #expect(FillingRows.restHeight(height: 868, first: 300, spacing: 14, minimum: 220) == 554)
        #expect(FillingRows.restHeight(height: 368, first: 300, spacing: 14, minimum: 220) == 220)
    }

    /// The rows add up to the height asked for, already in the first layout.
    @Test func rowsFillTheHeightInOneLayout() {
        let rows = FillingRows(height: 600, spacing: 10, minimumRest: 100) {
            Color.clear.frame(height: 200)
            Color.clear
        }
        let host = NSHostingView(rootView: rows.frame(width: 300))
        #expect(host.fittingSize == CGSize(width: 300, height: 600))
    }
}
