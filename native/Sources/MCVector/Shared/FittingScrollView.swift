// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI

/// A scroll view for a page that fills the window and scrolls only when it has to.
/// `content` gets the size to fill, known before the first layout: measuring it after
/// drawing shows a scroll bar for a moment, which also moves the page sideways where
/// scroll bars always show.
struct FittingScrollView<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content

    /// The size to fill in `size`. One point stays free: while a screen comes in, scaled,
    /// rounding makes a page of exactly the visible height one pixel too tall.
    static func fillSize(in size: CGSize) -> CGSize {
        CGSize(width: size.width, height: max(0, size.height.rounded(.down) - 1))
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView { content(Self.fillSize(in: geometry.size)) }
        }
    }
}

/// Two rows: the first as tall as it needs, the second takes the rest of `height`, but
/// never less than `minimumRest`.
struct FillingRows: Layout {
    var height: CGFloat
    var spacing: CGFloat
    var minimumRest: CGFloat

    static func restHeight(height: CGFloat, first: CGFloat, spacing: CGFloat, minimum: CGFloat) -> CGFloat {
        max(minimum, height - first - spacing)
    }

    private func heights(width: CGFloat?, subviews: Subviews) -> (first: CGFloat, rest: CGFloat) {
        let first = subviews.first?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 0
        return (first, Self.restHeight(height: height, first: first, spacing: spacing, minimum: minimumRest))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = heights(width: proposal.width, subviews: subviews)
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: rows.first + spacing + rows.rest)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let rows = heights(width: bounds.width, subviews: subviews)
        subviews[0].place(
            at: bounds.origin, anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: rows.first))
        subviews[1].place(
            at: CGPoint(x: bounds.minX, y: bounds.minY + rows.first + spacing), anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: rows.rest))
    }
}
