// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Retained chat layout environment defaults. Not the original Droppy Code.
import AIAssistantCore
import SwiftUI

@available(macOS 26, *)
extension EnvironmentValues {
    @Entry var reserveSlideLeading: CGFloat = 0
    @Entry var reserveSlideOffset: CGFloat = 0
    @Entry var chatColumnIsShown = true
}
