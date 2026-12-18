// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained Claude and Codex selection and executable lookup; model catalogs now come from the CLIs (Claude's initialize reply, Codex's model/list), cached in the settings. Not the original Droppy Code.
import Foundation
import Observation

public struct ProviderStatus: Equatable, Sendable {
    public enum Auth: Equatable, Sendable {
        case unknown
        case signedIn(String?)
        case signedOut
    }
    public var executable: URL?
    public var version: String?
    public var auth: Auth = .unknown
    public var isChecking = false
    public var onDeviceAvailability: OnDeviceAvailability?
    public var isInstalled: Bool { executable != nil }
    public var isAvailable: Bool { onDeviceAvailability.map { $0 == .available } ?? isInstalled }

    public init(
        executable: URL?, version: String? = nil, auth: Auth = .unknown, isChecking: Bool = false,
        onDeviceAvailability: OnDeviceAvailability? = nil
    ) {
        self.executable = executable
        self.version = version
        self.auth = auth
        self.isChecking = isChecking
        self.onDeviceAvailability = onDeviceAvailability
    }

    public var summary: String {
        if let onDeviceAvailability { return onDeviceAvailability.defaultMessage }
        guard isInstalled else { return "Not installed" }
        return switch auth {
        case .signedIn(let account): account.map { "Signed in as \($0)" } ?? "Signed in"
        case .signedOut: "Not signed in"
        case .unknown: version.map { "Installed · \($0)" } ?? "Installed"
        }
    }
}

/// Resolves assistant providers and keeps the CLI model catalogs.
@MainActor
@Observable
public final class ProviderRegistry {
    @ObservationIgnored private let settings: any ProviderSettings
    @ObservationIgnored private let executableResolver: ProviderExecutableResolver
    @ObservationIgnored private var providerEnvironmentPaths: [ProviderKind: String] = [:]
    public private(set) var statuses: [ProviderKind: ProviderStatus] = [:]
    private var catalogs: [ProviderKind: [ModelOption]]
    /// Providers whose model catalog is being fetched (the Models settings page shows it).
    public private(set) var loadingCatalogs: Set<ProviderKind> = []

    private static let seedCatalogs: [ProviderKind: [ModelOption]] = [
        .claude: [
            // Named after the CLI, not "Default": the chip pairs the name with the effort, and
            // "Default Default" read as a bug until the CLI sent its own catalog.
            ModelOption(
                id: "default", name: "Claude", detail: "Claude Code's recommended model",
                efforts: ["low", "medium", "high", "xhigh", "max"], defaultEffort: "medium", isDefault: true,
                fastTier: "fast"),
            ModelOption(
                id: "opus", name: "Opus", efforts: ["low", "medium", "high", "xhigh", "max"], fastTier: "fast"),
            ModelOption(id: "sonnet", name: "Sonnet", efforts: ["low", "medium", "high", "xhigh", "max"]),
            ModelOption(id: "haiku", name: "Haiku"),
        ],
        .codex: [
            ModelOption(
                id: "default", name: "Codex", detail: "Codex's recommended model",
                efforts: ["low", "medium", "high", "xhigh"], defaultEffort: "medium", isDefault: true)
        ],
        // One entry, so the model list can offer it (greyed out with the reason while unavailable).
        .appleIntelligence: [
            ModelOption(id: "system", name: "Apple Intelligence", detail: "On-device model", isDefault: true)
        ],
    ]

    public convenience init(settings: AssistantSettings) {
        self.init(settings: settings, executableResolver: ProviderExecutableResolver())
    }

    /// Fetches a provider's model list with its CLI; replaced in tests.
    typealias CatalogLoader = @MainActor (ProviderKind, URL, [String: String]) async throws -> [ModelOption]

    @ObservationIgnored private let catalogLoader: CatalogLoader
    /// Providers whose catalog came from the provider itself during this launch.
    @ObservationIgnored private var liveCatalogs: Set<ProviderKind> = []

    init(
        settings: any ProviderSettings,
        executableResolver: ProviderExecutableResolver,
        catalogLoader: CatalogLoader? = nil
    ) {
        self.settings = settings
        self.executableResolver = executableResolver
        self.catalogLoader = catalogLoader ?? Self.liveCatalogLoader
        // The catalog from the last launch beats the seed until the CLI answers.
        catalogs = Self.seedCatalogs
        for provider in ProviderKind.allCases where provider.supportsModels {
            if let cached = settings.cachedCatalog(for: provider), !cached.isEmpty { catalogs[provider] = cached }
        }
    }

    private static let liveCatalogLoader: CatalogLoader = { provider, executable, environment in
        let directory = FileManager.default.homeDirectoryForCurrentUser
        switch provider {
        case .claude:
            return try await ClaudeSession.loadModelCatalog(
                executable: executable, directory: directory, environment: environment)
        case .codex:
            return try await CodexSession.loadModelCatalog(
                executable: executable, directory: directory, environment: environment)
        case .appleIntelligence: return []
        }
    }

    public var availableProviders: [ProviderKind] {
        ProviderKind.allCases.filter { settings.isEnabled($0) }
    }

    public func status(_ provider: ProviderKind) -> ProviderStatus {
        if let status = statuses[provider] { return status }
        if provider == .appleIntelligence {
            return ProviderStatus(executable: nil, onDeviceAvailability: .current)
        }
        return ProviderStatus(executable: executable(for: provider))
    }

    /// Rechecks the on-device model after the system settings or download state changes.
    @discardableResult
    public func refreshOnDeviceAvailability() -> ProviderStatus {
        let status = ProviderStatus(executable: nil, onDeviceAvailability: .current)
        statuses[.appleIntelligence] = status
        return status
    }

    func countsAsInstalled(_ provider: ProviderKind) -> Bool {
        if provider == .appleIntelligence { return status(provider).isAvailable }
        return statuses[provider]?.isInstalled ?? true
    }

    private func executableEnvironmentKeys(for provider: ProviderKind) -> [String] {
        switch provider {
        case .claude: ["ASSISTANT_LAB_CLAUDE_EXECUTABLE", "MCVECTOR_CLAUDE_EXECUTABLE", "CLAUDE_EXECUTABLE"]
        case .codex: ["ASSISTANT_LAB_CODEX_EXECUTABLE", "MCVECTOR_CODEX_EXECUTABLE", "CODEX_EXECUTABLE"]
        case .appleIntelligence: []
        }
    }

    func executable(for provider: ProviderKind) -> URL? {
        guard let executableName = provider.executableName else { return nil }
        if let status = statuses[provider] { return status.executable }
        let override = settings.binaryPath(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return LoginEnvironment.which(override, in: environment(for: provider)) }
        let keys = executableEnvironmentKeys(for: provider)
        for key in keys {
            guard let path = ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                !path.isEmpty
            else { continue }
            return LoginEnvironment.which(path, in: environment(for: provider))
        }
        return LoginEnvironment.which(executableName, in: environment(for: provider))
    }

    /// Resolves the CLI and captures the same login-shell PATH that child processes should use.
    @ObservationIgnored private var executableResults: [ProviderKind: (override: String, result: ResolvedExecutable?)] =
        [:]

    public func resolvedExecutable(for provider: ProviderKind) async -> ResolvedExecutable? {
        await resolvedExecutable(for: provider, forceRefresh: false)
    }

    package func resolvedExecutable(for provider: ProviderKind, forceRefresh: Bool) async -> ResolvedExecutable? {
        guard provider.usesExecutable else { return nil }
        let override = settings.binaryPath(for: provider)
        if forceRefresh {
            executableResults[provider] = nil
            providerEnvironmentPaths[provider] = nil
        } else if let cached = executableResults[provider], cached.override == override {
            return cached.result
        } else {
            providerEnvironmentPaths[provider] = nil
        }
        let keys = executableEnvironmentKeys(for: provider)
        let environmentOverride = keys.lazy.compactMap { key in
            ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.first { !$0.isEmpty }
        let result = await executableResolver.resolve(
            provider: provider,
            settingsOverride: settings.binaryPath(for: provider),
            environmentOverride: environmentOverride
        )
        if let environmentPath = result.environmentPath {
            providerEnvironmentPaths[provider] = environmentPath
        }
        let current = statuses[provider] ?? ProviderStatus(executable: nil)
        statuses[provider] = ProviderStatus(
            executable: result.executable?.url,
            version: result.executable?.version,
            auth: current.auth,
            isChecking: false
        )
        executableResults[provider] = (override, result.executable)
        return result.executable
    }

    public func environment(for provider: ProviderKind) -> [String: String] {
        let apiKeyName: String
        switch provider {
        case .claude: apiKeyName = "ANTHROPIC_API_KEY"
        case .codex: apiKeyName = "OPENAI_API_KEY"
        case .appleIntelligence: return [:]
        }
        var environment = LoginEnvironment.current
        if let path = providerEnvironmentPaths[provider] {
            environment["PATH"] = path
        }
        environment["CLAUDECODE"] = nil
        let apiKey = settings.apiKey(for: provider)
        if !apiKey.isEmpty { environment[apiKeyName] = apiKey }
        #if DEBUG
            // Capture runs (debug builds): LIVE_CLAUDE_ENV="KEY=value KEY=value" reaches the CLI, e.g.
            // CLAUDE_CODE_DISABLE_CLAUDE_MDS=1 so the user's own CLAUDE.md does not steer a
            // scripted conversation.
            if provider == .claude, let extra = ProcessInfo.processInfo.environment["LIVE_CLAUDE_ENV"] {
                for pair in extra.split(separator: " ") {
                    let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                    if parts.count == 2 { environment[parts[0]] = parts[1] }
                }
            }
        #endif
        return environment
    }

    public func models(for provider: ProviderKind) -> [ModelOption] {
        catalogs[provider] ?? Self.seedCatalogs[provider] ?? []
    }

    public func model(_ id: String?, for provider: ProviderKind) -> ModelOption? {
        guard let id, !id.isEmpty else { return defaultModel(for: provider) }
        return models(for: provider).first { $0.id == id }
    }

    public func defaultModel(for provider: ProviderKind) -> ModelOption? {
        models(for: provider).first(where: \.isDefault) ?? models(for: provider).first
    }

    /// Replaces a catalog with models the provider itself reported, and remembers them
    /// in the settings so the next launch starts from them.
    func updateCatalog(_ models: [ModelOption], for provider: ProviderKind) {
        guard provider.supportsModels, !models.isEmpty else { return }
        catalogs[provider] = models
        liveCatalogs.insert(provider)
        settings.rememberCatalog(models, for: provider)
    }

    /// Fetches the provider's own model list: Claude Code's `initialize` reply, Codex's
    /// `model/list` over app-server. A catalog is fetched once per launch unless `force`;
    /// a failed fetch keeps the cached catalog (from an earlier launch), then the seed.
    public func loadCatalog(_ provider: ProviderKind, force: Bool = false) async {
        guard provider.supportsModels else { return }
        if !force, liveCatalogs.contains(provider) { return }
        guard !loadingCatalogs.contains(provider) else { return }
        loadingCatalogs.insert(provider)
        defer { loadingCatalogs.remove(provider) }
        guard let executable = await resolvedExecutable(for: provider)?.url else { return }
        let environment = environment(for: provider)
        do {
            let models = try await catalogLoader(provider, executable, environment)
            updateCatalog(models, for: provider)
        } catch {
            // Offline, signed out or an older CLI: the cached or seed catalog stays.
        }
    }

    func makeSession(configuration: SessionConfiguration) -> any ProviderSession {
        var resolved = configuration
        if resolved.executable == nil { resolved.executable = executable(for: configuration.provider) }
        if resolved.environment.isEmpty { resolved.environment = environment(for: configuration.provider) }
        return switch configuration.provider {
        case .claude: ClaudeSession(configuration: resolved)
        case .codex: CodexSession(configuration: resolved)
        case .appleIntelligence:
            FoundationModelsSession(
                configuration: resolved,
                availability: { [weak self] in
                    self?.refreshOnDeviceAvailability().onDeviceAvailability ?? .current
                })
        }
    }
}
