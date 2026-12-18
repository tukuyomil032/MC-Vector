// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported shared UI support across modules; Disabled capture runs while retaining the defaults accessor; a debug-only switch for the host's part captures. Not the original Droppy Code.
import Foundation

public enum CaptureRun {
    public static var defaults: UserDefaults? { nil }

    #if DEBUG
        /// Host capture tooling (debug builds): the composer's model chip opens its effort popover
        /// as soon as it shows, so the real popover can be captured.
        @MainActor public static var opensModelPopover = false
        /// With `opensModelPopover`: the popover starts on its model list instead of the effort.
        @MainActor public static var opensModelList = false
    #endif
}
