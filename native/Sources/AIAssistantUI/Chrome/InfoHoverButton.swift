// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; added modified-version attribution; retained chat presentation and used verbatim accessibility text. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

/// An info mark that opens its explainer on hover and keeps it open while the
/// pointer is over the popover, closing a beat after the pointer leaves both.
@available(macOS 26, *)
struct InfoHoverButton<Content: View>: View {
    let help: String
    var width: CGFloat = 360
    @ViewBuilder let content: () -> Content

    @State private var isHovering = false
    @State private var isOverPopover = false
    @State private var isPresented = false
    @State private var closeTask: Task<Void, Never>?

    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(.callout, weight: .medium))
            .foregroundStyle(Chrome.secondaryText.opacity(isHovering ? 1 : 0.6))
            .frame(width: 20, height: 20)
            .contentShape(.rect)
            .focusable(false)
            .help(help)
            .accessibilityLabel(Text(verbatim: help))
            .accessibilityAddTraits(.isButton)
            .onHover { over in
                isHovering = over
                if over {
                    closeTask?.cancel()
                    isPresented = true
                } else {
                    scheduleClose()
                }
            }
            .onTapGesture { isPresented.toggle() }
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                content()
                    .frame(width: width)
                    .onHover { over in
                        isOverPopover = over
                        if over {
                            closeTask?.cancel()
                        } else {
                            scheduleClose()
                        }
                    }
            }
    }

    private func scheduleClose() {
        closeTask?.cancel()
        closeTask = Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard !Task.isCancelled, !isHovering, !isOverPopover else { return }
            isPresented = false
        }
    }
}
