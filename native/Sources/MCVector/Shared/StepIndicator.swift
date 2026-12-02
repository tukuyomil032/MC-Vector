// SPDX-License-Identifier: GPL-3.0-or-later

import GlassKit
import SwiftUI

/// Numbered steps joined by a line, like the React Stepper: done steps show a
/// check, the current one a ring, later ones a muted number. The line fills
/// and the marks change with a spring as `current` advances.
struct StepIndicator: View {
    let titles: [String]
    /// Index of the current step; `titles.count` means all done.
    let current: Int

    /// How one step is drawn.
    enum Mark: Equatable {
        case done, current, upcoming
    }

    static func mark(_ index: Int, current: Int) -> Mark {
        index < current ? .done : index == current ? .current : .upcoming
    }

    /// The line into a step and the line out of it: filled up to the current
    /// step, hidden before the first and after the last.
    static func connectors(_ index: Int, count: Int, current: Int)
        -> (into: (filled: Bool, hidden: Bool), out: (filled: Bool, hidden: Bool))
    {
        ((index <= current, index == 0), (index < current, index == count - 1))
    }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(titles.enumerated()), id: \.offset) { index, title in
                let lines = Self.connectors(index, count: titles.count, current: current)
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        connector(filled: lines.into.filled, hidden: lines.into.hidden)
                        mark(index)
                        connector(filled: lines.out.filled, hidden: lines.out.hidden)
                    }
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(Self.mark(index, current: current) == .upcoming ? .secondary : .primary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(Motion.spring, value: current)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func mark(_ index: Int) -> some View {
        ZStack {
            switch Self.mark(index, current: current) {
            case .done:
                Circle().fill(Color.accentColor)
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            case .current:
                Circle().fill(Color.accentColor.opacity(0.15))
                Circle().strokeBorder(Color.accentColor, lineWidth: 2)
                Text("\(index + 1)").font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
            case .upcoming:
                Circle().strokeBorder(.tertiary, lineWidth: 1.5)
                Text("\(index + 1)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 24, height: 24)
    }

    private func connector(filled: Bool, hidden: Bool) -> some View {
        ZStack(alignment: .leading) {
            Capsule().fill(.quaternary)
            Capsule().fill(Color.accentColor).scaleEffect(x: filled ? 1 : 0, anchor: .leading)
        }
        .frame(height: 2)
        .opacity(hidden ? 0 : 1)
    }
}
