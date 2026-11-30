// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import Testing

@testable import MCVector

@Suite("EqualColumns")
@MainActor
struct EqualColumnsTests {
    @Test func columnsShareTheWidthLessTheGaps() {
        #expect(EqualColumns.columnWidth(300, count: 3, spacing: 15) == 90)
        #expect(EqualColumns.columnWidth(100, count: 1, spacing: 15) == 100)
    }

    @Test func tooNarrowGivesZeroNotNegative() {
        #expect(EqualColumns.columnWidth(10, count: 3, spacing: 15) == 0)
    }

    @Test func noColumnsHaveNoWidth() {
        #expect(EqualColumns.columnWidth(300, count: 0, spacing: 15) == 0)
    }

    @Test func columnsStartOneColumnAndGapApart() {
        #expect(EqualColumns.columnX(0, minX: 10, column: 90, spacing: 15) == 10)
        #expect(EqualColumns.columnX(2, minX: 10, column: 90, spacing: 15) == 220)
    }

    @Test func theLastColumnEndsAtTheRightEdge() {
        let width: CGFloat = 400
        let count = 4
        let spacing: CGFloat = 14
        let column = EqualColumns.columnWidth(width, count: count, spacing: spacing)
        let end = EqualColumns.columnX(count - 1, minX: 0, column: column, spacing: spacing) + column
        #expect(abs(end - width) < 0.001)
    }

    @Test func theDefaultSpacingIsFourteen() {
        #expect(EqualColumns().spacing == 14)
    }
}
