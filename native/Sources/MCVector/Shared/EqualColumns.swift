// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// Lays children out side by side with exactly equal widths, unlike HStack,
/// which hands out width by each child's minimum size. Height is the tallest
/// child's height unless the container proposes one.
struct EqualColumns: Layout {
    var spacing: CGFloat = 14

    /// One column's width when `count` columns share `width` with `spacing`
    /// between them; never negative.
    static func columnWidth(_ width: CGFloat, count: Int, spacing: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        return max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
    }

    /// Where column `index` starts.
    static func columnX(_ index: Int, minX: CGFloat, column: CGFloat, spacing: CGFloat) -> CGFloat {
        minX + CGFloat(index) * (column + spacing)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let gaps = spacing * CGFloat(subviews.count - 1)
        let width =
            proposal.width
            ?? subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +) + gaps
        let column = Self.columnWidth(width, count: subviews.count, spacing: spacing)
        let height =
            proposal.height
            ?? subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max()
            ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let column = Self.columnWidth(bounds.width, count: subviews.count, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(
                    x: Self.columnX(index, minX: bounds.minX, column: column, spacing: spacing), y: bounds.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: column, height: bounds.height)
            )
        }
    }
}
