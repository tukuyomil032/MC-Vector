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
    public var isInstalled: Bool { executable != nil }

    public init(executable: URL?, version: String? = nil, auth: Auth = .unknown, isChecking: Bool = false) {
        self.executable = executable
        self.version = version
        self.auth = auth
        self.isChecking = isChecking
    }

    public var summary: String {
        guard isInstalled else { return "Not installed" }
        return switch auth {
        case .signedIn(let account): account.map { "Signed in as \($0)" } ?? "Signed in"
        case .signedOut: "Not signed in"
        case .unknown: version.map { "Installed · \($0)" } ?? "Installed"
        }
    }
}

/// Resolves the two supported CLI providers and keeps their small model catalogs.
@MainActor
@Observable
public final class ProviderRegistry {
    @ObservationIgnored private let settings: any ProviderSettings
    @ObservationIgnored private let executableResolver: ProviderExecutableResolver
    @ObservationIgnored private var loginShellPath: String?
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
        for provider in ProviderKind.allCases {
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
        }
    }

    public var availableProviders: [ProviderKind] {
        ProviderKind.allCases.filter { settings.isEnabled($0) }
    }

    public func status(_ provider: ProviderKind) -> ProviderStatus {
        statuses[provider] ?? ProviderStatus(executable: executable(for: provider))
    }

    func countsAsInstalled(_ provider: ProviderKind) -> Bool {
        statuses[provider]?.isInstalled ?? true
    }

    func executable(for provider: ProviderKind) -> URL? {
        if let status = statuses[provider] { return status.executable }
        let override = settings.binaryPath(for: provider).trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty { return LoginEnvironment.which(override, in: environment(for: provider)) }
        let keys =
            provider == .claude
            ? ["ASSISTANT_LAB_CLAUDE_EXECUTABLE", "MCVECTOR_CLAUDE_EXECUTABLE", "CLAUDE_EXECUTABLE"]
            : ["ASSISTANT_LAB_CODEX_EXECUTABLE", "MCVECTOR_CODEX_EXECUTABLE", "CODEX_EXECUTABLE"]
        for key in keys {
            guard let path = ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
                !path.isEmpty
            else { continue }
            return LoginEnvironment.which(path, in: environment(for: provider))
        }
        return LoginEnvironment.which(provider.executableName, in: environment(for: provider))
    }

    /// Resolves the CLI and captures the same login-shell PATH that child processes should use.
    @ObservationIgnored private var executableResults: [ProviderKind: (override: String, result: ResolvedExecutable?)] =
        [:]

    public func resolvedExecutable(for provider: ProviderKind) async -> ResolvedExecutable? {
        let override = settings.binaryPath(for: provider)
        if let cached = executableResults[provider], cached.override == override { return cached.result }
        let keys =
            provider == .claude
            ? ["ASSISTANT_LAB_CLAUDE_EXECUTABLE", "MCVECTOR_CLAUDE_EXECUTABLE", "CLAUDE_EXECUTABLE"]
            : ["ASSISTANT_LAB_CODEX_EXECUTABLE", "MCVECTOR_CODEX_EXECUTABLE", "CODEX_EXECUTABLE"]
        let environmentOverride = keys.lazy.compactMap { key in
            ProcessInfo.processInfo.environment[key]?.trimmingCharacters(in: .whitespacesAndNewlines)
        }.first { !$0.isEmpty }
        let result = await executableResolver.resolve(
            provider: provider,
            settingsOverride: settings.binaryPath(for: provider),
            environmentOverride: environmentOverride
        )
        loginShellPath = result.loginPath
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
        var environment = LoginEnvironment.current
        if let loginShellPath {
            environment["PATH"] = loginShellPath
        }
        environment["CLAUDECODE"] = nil
        if !settings.apiKey(for: provider).isEmpty {
            let key = provider == .claude ? "ANTHROPIC_API_KEY" : "OPENAI_API_KEY"
            environment[key] = settings.apiKey(for: provider)
        }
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
        guard !models.isEmpty else { return }
        catalogs[provider] = models
        liveCatalogs.insert(provider)
        settings.rememberCatalog(models, for: provider)
    }

    /// Fetches the provider's own model list: Claude Code's `initialize` reply, Codex's
    /// `model/list` over app-server. A catalog is fetched once per launch unless `force`;
    /// a failed fetch keeps the cached catalog (from an earlier launch), then the seed.
    public func loadCatalog(_ provider: ProviderKind, force: Bool = false) async {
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
        }
    }
}
