import AIAssistantCore
// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Removed Hydra mentions, delegation and merge actions; retained Markdown rendering and streaming. Not the original Droppy Code.
import AppKit
import SwiftUI

/// The pointing hand over a link and the head card over a mention. `LinkTextView` has no
/// tracking areas (AppKit rebuilds them every scrolled frame), so the cursor comes from here.
@available(macOS 26, *)
struct LinkHoverModifier: ViewModifier {
    /// Weak, so a scrolled-away paragraph isn't kept alive.
    let linkView: WeakView
    @Binding var showsHand: Bool

    func body(content: Content) -> some View {
        return
            content
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard let view = linkView.value as? LinkTextView else { return }
                switch phase {
                case .active(let point):
                    let overLink = view.hasLink(at: point)
                    if overLink != showsHand {
                        showsHand = overLink
                        if overLink { NSCursor.pointingHand.push() } else { NSCursor.pop() }
                    }
                case .ended:
                    endHover()
                }
            }
            .onDisappear {
                endHover()
            }
    }

    private func endHover() {
        if showsHand {
            NSCursor.pop()
            showsHand = false
        }
    }
}
