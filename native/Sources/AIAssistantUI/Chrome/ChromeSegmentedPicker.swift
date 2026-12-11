// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Added modified-version attribution; retained chat presentation; public so the host can offer it as a segmented control style. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

// A row control that shows every option as a small button in one glass capsule strip,
// the chosen one filled. For rows whose options are a few short words or numbers and
// need no picture; an option may draw an SF Symbol in place of its word.

/// One option of the strip: its title, read out and shown unless `symbol` draws in its place.
@available(macOS 26, *)
public struct ChromeSegmentedOption<Value: Hashable> {
    let value: Value
    let title: String
    /// An SF Symbol shown instead of the title; the title stays the accessibility label.
    var symbol: String? = nil

    public init(value: Value, title: String, symbol: String? = nil) {
        self.value = value
        self.title = title
        self.symbol = symbol
    }
}

/// The row control: one small button per option, the chosen one filled.
@available(macOS 26, *)
public struct ChromeSegmentedPicker<Value: Hashable>: View {
    let options: [ChromeSegmentedOption<Value>]
    @Binding var selection: Value

    public init(options: [ChromeSegmentedOption<Value>], selection: Binding<Value>) {
        self.options = options
        self._selection = selection
    }

    init(options: [(value: Value, title: String)], selection: Binding<Value>) {
        self.init(
            options: options.map { ChromeSegmentedOption(value: $0.value, title: $0.title) }, selection: selection)
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                ChromeSegment(title: option.title, symbol: option.symbol, isSelected: option.value == selection) {
                    withAnimation(Chrome.hover) { selection = option.value }
                }
            }
        }
        .padding(.horizontal, 3)
        .frame(height: Chrome.capsuleContentHeight)
        .chromeGlassCapsule()
        .fixedSize()
        .accessibilityElement(children: .contain)
        .background { NoWindowDragArea() }
    }
}

/// One segment: a small capsule button, filled while chosen.
@available(macOS 26, *)
private struct ChromeSegment: View {
    let title: String
    let symbol: String?
    let isSelected: Bool
    let select: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: select) {
            label
                .font(.system(.callout, weight: isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Chrome.primaryText : Chrome.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(minWidth: 26)
                .frame(height: 22)
                .background(
                    Capsule(style: .continuous).fill(
                        isSelected ? Chrome.accent.opacity(0.22) : Chrome.overlay(isHovering ? 0.08 : 0))
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Chrome.hover) { isHovering = hovering }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(Text(verbatim: title))
    }

    @ViewBuilder
    private var label: some View {
        if let symbol {
            Image(systemName: symbol)
        } else {
            Text(verbatim: title)
        }
    }
}
