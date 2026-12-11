// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained the settings interface for Claude and Codex. Not the original Droppy Code.
import Foundation

/// What the provider registry needs from the settings: which providers are switched on,
/// where their binaries and keys are, and the model each last ran. The app's settings
/// object conforms; the registry never sees the rest of it.
@MainActor
protocol ProviderSettings: AnyObject {
    func isEnabled(_ provider: ProviderKind) -> Bool
    func binaryPath(for provider: ProviderKind) -> String
    func lastModel(for provider: ProviderKind) -> String?
    func apiKey(for provider: ProviderKind) -> String
    func cachedCatalog(for provider: ProviderKind) -> [ModelOption]?
    func rememberCatalog(_ models: [ModelOption], for provider: ProviderKind)
}

extension ProviderSettings {
    func cachedCatalog(for provider: ProviderKind) -> [ModelOption]? { nil }
    func rememberCatalog(_ models: [ModelOption], for provider: ProviderKind) {}
}
