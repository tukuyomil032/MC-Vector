// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): separated UI module with macOS 26 availability; Added concurrency conformance for the existing glass API. Not the original Droppy Code.
// AssistantGlassStyle is a value wrapper around an optional main-actor provider. The
// provider's methods and implementations stay main-actor isolated; sending the wrapper
// across SwiftUI's environment boundary does not send provider state off that actor.
@available(macOS 26, *)
extension AssistantGlassStyle: @unchecked Sendable {}
