// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorEditorKit
import SwiftUI

/// Documentation for one config key: shown beside the suggestion list and in
/// the hover card. Key names, types and values stay as written in the file;
/// only the description is localized.
struct EditorDocCard: View {
    let entry: SchemaEntry
    var diagnostic: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let diagnostic {
                Label {
                    Text(diagnostic)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .font(.callout)
                Divider()
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(entry.path)
                    .font(.system(.callout, design: .monospaced).weight(.semibold))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Text(entry.type.rawValue)
                    .font(.caption.monospaced())
                    .foregroundStyle(.cardDetail)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
            Text(entry.doc.text(language: L10n.language))
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            facts
        }
        .padding(12)
    }

    @ViewBuilder
    private var facts: some View {
        let hasRange = entry.min != nil || entry.max != nil
        if Self.hasFacts(entry) {
            VStack(alignment: .leading, spacing: 5) {
                if let value = entry.default {
                    fact(L10n.t("native.editor.doc.default")) {
                        Text(value.displayText).font(.caption.monospaced())
                    }
                }
                if hasRange {
                    fact(L10n.t("native.editor.doc.range")) {
                        Text(Self.rangeText(min: entry.min, max: entry.max))
                            .font(.caption.monospaced())
                    }
                }
                if let values = entry.values, !values.isEmpty {
                    fact(L10n.t("native.editor.doc.values")) {
                        FlowLayout(spacing: 4) {
                            ForEach(values, id: \.self) { value in
                                Text(value)
                                    .font(.caption.monospaced())
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }
                }
                if let since = entry.since {
                    fact(L10n.t("native.editor.doc.since")) { Text(since).font(.caption.monospaced()) }
                }
                if let until = entry.until {
                    fact(L10n.t("native.editor.doc.until")) { Text(until).font(.caption.monospaced()) }
                }
            }
            .foregroundStyle(.cardDetail)
        }
    }

    private func fact(_ title: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .frame(minWidth: 52, alignment: .leading)
            value()
        }
    }

    /// The facts block shows when the entry has any of them.
    nonisolated static func hasFacts(_ entry: SchemaEntry) -> Bool {
        entry.default != nil || entry.min != nil || entry.max != nil || !(entry.values ?? []).isEmpty
            || entry.since != nil || entry.until != nil
    }

    /// "0 – 20"; an open end is "…".
    nonisolated static func rangeText(min: Double?, max: Double?) -> String {
        "\(min.map(number) ?? "…") – \(max.map(number) ?? "…")"
    }

    nonisolated static func number(_ value: Double) -> String {
        // Int(exactly:) is nil for fractions, NaN, infinity and values past
        // Int's range (forge-common's 2^63 max), which Int(_:) traps on.
        Int(exactly: value).map(String.init) ?? String(value)
    }
}

/// Places children left to right and wraps them onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return Self.fittingSize(Self.frames(sizes, width: width, spacing: spacing), width: width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        for (subview, frame) in zip(subviews, Self.frames(sizes, width: bounds.width, spacing: spacing)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    /// Each child left to right from (0, 0); a child that would cross `width`
    /// starts the next line (a line's first child always stays, however wide).
    static func frames(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat) -> [CGRect] {
        var (cursorX, cursorY, rowHeight) = (CGFloat(0), CGFloat(0), CGFloat(0))
        return sizes.map { size in
            if cursorX > 0, cursorX + size.width > width {
                cursorY += rowHeight + spacing
                (cursorX, rowHeight) = (0, 0)
            }
            let frame = CGRect(origin: CGPoint(x: cursorX, y: cursorY), size: size)
            cursorX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            return frame
        }
    }

    /// The widest line (no wider than `width`) by the bottom of the last line.
    static func fittingSize(_ frames: [CGRect], width: CGFloat) -> CGSize {
        CGSize(
            width: min(frames.map(\.maxX).max() ?? 0, width),
            height: frames.map(\.maxY).max() ?? 0)
    }
}
