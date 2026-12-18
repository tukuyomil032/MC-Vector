// SPDX-License-Identifier: AGPL-3.0-only
// Provider CLI lookup order and login-shell environment tests.
// Modified for MC-Vector (2026-12): Ported Core tests to the native module and source-mirrored layout. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct ProviderExecutableResolverTests {
    @Test func settingsOverrideWinsAndLoginShellIsLookedUpOnce() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let settingsExecutable = try makeExecutable(named: "claude", in: root.appendingPathComponent("settings"))
        let environmentExecutable = try makeExecutable(named: "claude", in: root.appendingPathComponent("environment"))
        let loginExecutable = try makeExecutable(named: "claude", in: root.appendingPathComponent("login"))
        let pathDirectory = root.appendingPathComponent("path")
        let counter = LockedCounter()
        let resolver = makeResolver(
            home: root.appendingPathComponent("home"),
            environment: ["PATH": pathDirectory.path],
            snapshot: LoginShellSnapshot(path: pathDirectory.path, commandPath: loginExecutable.path),
            version: "2.8.1",
            lookupCounter: counter
        )

        let result = await resolver.resolve(
            provider: .claude,
            settingsOverride: settingsExecutable.path,
            environmentOverride: environmentExecutable.path
        )

        #expect(result.executable?.url == settingsExecutable.standardizedFileURL)
        #expect(result.executable?.version == "2.8.1")
        #expect(result.executable?.source == .settingsOverride)
        #expect(result.loginPath == pathDirectory.path)
        #expect(counter.value == 1)
    }

    @Test func codexAppendsKnownNodeDirectoryAndVersionCheckUsesTheResolvedPath() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let home = root.appendingPathComponent("home")
        let nodeDirectory = home.appendingPathComponent(".local/bin")
        _ = try makeExecutable(named: "node", in: nodeDirectory)
        _ = try makeExecutable(named: "node", in: home.appendingPathComponent(".claude/local"))
        let providerDirectory = root.appendingPathComponent("provider-bin")
        let codex = try makeExecutable(named: "codex", in: providerDirectory)
        let claude = try makeExecutable(named: "claude", in: providerDirectory)
        let capturedPaths = CapturedPaths()
        let resolver = makeEnvironmentAwareResolver(
            home: home,
            environment: ["PATH": providerDirectory.path],
            snapshot: LoginShellSnapshot(path: providerDirectory.path, commandPath: codex.path),
            capturedPaths: capturedPaths
        )

        let codexResult = await resolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
        let augmentedPath = "\(providerDirectory.path):\(nodeDirectory.path)"
        #expect(codexResult.loginPath == providerDirectory.path)
        #expect(codexResult.environmentPath == augmentedPath)
        #expect(capturedPaths.values == [augmentedPath])

        _ = try makeExecutable(named: "node", in: providerDirectory)
        let codexWithNodeAlreadyInPath = await resolver.resolve(
            provider: .codex, settingsOverride: codex.path, environmentOverride: nil)
        #expect(codexWithNodeAlreadyInPath.environmentPath == providerDirectory.path)

        let claudeResult = await resolver.resolve(
            provider: .claude, settingsOverride: claude.path, environmentOverride: nil)
        #expect(claudeResult.executable?.url == claude.standardizedFileURL)
        #expect(claudeResult.environmentPath == providerDirectory.path)
        #expect(capturedPaths.values == [augmentedPath, providerDirectory.path, providerDirectory.path])
    }

    @Test func codexUsesProcessPathAsAugmentedFallbackWhenLoginPathIsEmpty() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let home = root.appendingPathComponent("home")
        let nodeDirectory = home.appendingPathComponent(".local/bin")
        _ = try makeExecutable(named: "node", in: nodeDirectory)
        let providerDirectory = root.appendingPathComponent("provider-bin")
        let codex = try makeExecutable(named: "codex", in: providerDirectory)
        let capturedPaths = CapturedPaths()
        let resolver = makeEnvironmentAwareResolver(
            home: home,
            environment: ["PATH": providerDirectory.path],
            snapshot: LoginShellSnapshot(path: "", commandPath: nil),
            capturedPaths: capturedPaths
        )

        let result = await resolver.resolve(provider: .codex, settingsOverride: codex.path, environmentOverride: nil)

        #expect(result.loginPath == nil)
        #expect(result.environmentPath == "\(providerDirectory.path):\(nodeDirectory.path)")
        #expect(capturedPaths.values == ["\(providerDirectory.path):\(nodeDirectory.path)"])
    }

    @Test func loginShellCommandPrecedesKnownLocationsAndPathFallback() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }

        let home = root.appendingPathComponent("home")
        let knownExecutable = try makeExecutable(named: "codex", in: home.appendingPathComponent(".local/bin"))
        let loginExecutable = try makeExecutable(named: "codex", in: root.appendingPathComponent("login"))
        let pathExecutable = try makeExecutable(named: "codex", in: root.appendingPathComponent("path"))
        let path = pathExecutable.deletingLastPathComponent().path
        let resolver = makeResolver(
            home: home,
            environment: ["PATH": path],
            snapshot: LoginShellSnapshot(path: path, commandPath: loginExecutable.path)
        )

        let loginResult = await resolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
        #expect(loginResult.executable?.url == loginExecutable.standardizedFileURL)
        #expect(loginResult.executable?.source == .loginShell)

        let knownOnlyResolver = makeResolver(
            home: home,
            environment: ["PATH": path],
            snapshot: LoginShellSnapshot(path: path, commandPath: nil)
        )
        let knownResult = await knownOnlyResolver.resolve(
            provider: .codex, settingsOverride: "", environmentOverride: nil)
        #expect(knownResult.executable?.url == knownExecutable.standardizedFileURL)
        #expect(knownResult.executable?.source == .knownLocation)
    }

    @Test func installerLocationsIncludeNpmNvmVoltaFnmPnpmAndBun() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")

        let customInstallDir = root.appendingPathComponent("codex-install")
        let nvmBin = root.appendingPathComponent("nvm-active-bin")
        let voltaBin = root.appendingPathComponent("volta/bin")
        let fnmBin = root.appendingPathComponent("fnm-active/bin")
        let pnpmHome = root.appendingPathComponent("pnpm-home")
        let bunBin = root.appendingPathComponent("bun/bin")
        let npmPrefix = root.appendingPathComponent("npm-prefix")
        let npmProbePrefix = root.appendingPathComponent("npm-probe-prefix")
        let pnpmProbeBin = root.appendingPathComponent("pnpm-probe-bin")

        let fixtures: [(String, [String: String], LoginShellSnapshot)] = [
            (
                customInstallDir.path, ["CODEX_INSTALL_DIR": customInstallDir.path],
                LoginShellSnapshot(path: "", commandPath: nil)
            ),
            (nvmBin.path, ["NVM_BIN": nvmBin.path], LoginShellSnapshot(path: "", commandPath: nil)),
            (
                voltaBin.path, ["VOLTA_HOME": voltaBin.deletingLastPathComponent().path],
                LoginShellSnapshot(path: "", commandPath: nil)
            ),
            (
                fnmBin.path, ["FNM_MULTISHELL_PATH": fnmBin.deletingLastPathComponent().path],
                LoginShellSnapshot(path: "", commandPath: nil)
            ),
            (pnpmHome.path, ["PNPM_HOME": pnpmHome.path], LoginShellSnapshot(path: "", commandPath: nil)),
            (
                bunBin.path, ["BUN_INSTALL": bunBin.deletingLastPathComponent().path],
                LoginShellSnapshot(path: "", commandPath: nil)
            ),
            (
                npmPrefix.appendingPathComponent("bin").path, ["NPM_CONFIG_PREFIX": npmPrefix.path],
                LoginShellSnapshot(path: "", commandPath: nil)
            ),
            (
                npmProbePrefix.appendingPathComponent("bin").path, [:],
                LoginShellSnapshot(path: "", commandPath: nil, npmGlobalPrefix: npmProbePrefix.path)
            ),
            (pnpmProbeBin.path, [:], LoginShellSnapshot(path: "", commandPath: nil, pnpmGlobalBin: pnpmProbeBin.path)),
        ]

        for (directoryPath, environment, snapshot) in fixtures {
            let executable = try makeExecutable(named: "codex", in: URL(fileURLWithPath: directoryPath))
            let resolver = makeResolver(
                home: home,
                environment: environment.merging(["PATH": ""]) { current, _ in current },
                snapshot: snapshot
            )
            let result = await resolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
            #expect(result.executable?.url == executable.standardizedFileURL)
            #expect(result.executable?.source == .knownLocation)
        }
    }

    @Test func versionManagedDirectoriesAndClaudeLocalAreSearched() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let nvmHome = root.appendingPathComponent("home-nvm")

        let nvmExecutable = try makeExecutable(
            named: "codex",
            in: nvmHome.appendingPathComponent(".nvm/versions/node/v22.14.0/bin")
        )
        let emptySnapshot = LoginShellSnapshot(path: "", commandPath: nil)
        let nvmResolver = makeResolver(
            home: nvmHome,
            environment: ["PATH": ""],
            snapshot: emptySnapshot
        )
        let nvmResult = await nvmResolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
        #expect(nvmResult.executable?.url == nvmExecutable.standardizedFileURL)
        #expect(nvmResult.executable?.source == .knownLocation)

        try FileManager.default.removeItem(at: nvmExecutable)
        let fnmHome = root.appendingPathComponent("home-fnm")
        let fnmExecutable = try makeExecutable(
            named: "codex",
            in: fnmHome.appendingPathComponent(".local/share/fnm/node-versions/v22.14.0/installation/bin")
        )
        let fnmResolver = makeResolver(
            home: fnmHome,
            environment: ["PATH": ""],
            snapshot: emptySnapshot
        )
        let fnmResult = await fnmResolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
        #expect(fnmResult.executable?.url == fnmExecutable.standardizedFileURL)
        #expect(fnmResult.executable?.source == .knownLocation)

        let claudeHome = root.appendingPathComponent("home-claude")
        let claudeExecutable = try makeExecutable(
            named: "claude", in: claudeHome.appendingPathComponent(".claude/local"))
        let claudeResolver = makeResolver(
            home: claudeHome,
            environment: ["PATH": ""],
            snapshot: emptySnapshot
        )
        let claudeResult = await claudeResolver.resolve(
            provider: .claude, settingsOverride: "", environmentOverride: nil)
        #expect(claudeResult.executable?.url == claudeExecutable.standardizedFileURL)
        #expect(claudeResult.executable?.source == .knownLocation)
    }

    @Test func defaultVoltaBunAndPnpmDirectoriesAreSearched() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let relativeDirectories = [
            ".volta/bin",
            ".bun/bin",
            "Library/pnpm/bin",
            ".local/share/pnpm",
        ]
        for (index, relativeDirectory) in relativeDirectories.enumerated() {
            let home = root.appendingPathComponent("home-\(index)")
            let directory = home.appendingPathComponent(relativeDirectory)
            let executable = try makeExecutable(named: "codex", in: directory)
            let resolver = makeResolver(
                home: home,
                environment: ["PATH": ""],
                snapshot: LoginShellSnapshot(path: "", commandPath: nil)
            )
            let result = await resolver.resolve(provider: .codex, settingsOverride: "", environmentOverride: nil)
            #expect(result.executable?.url == executable.standardizedFileURL)
            #expect(result.executable?.source == .knownLocation)
        }
    }

    @Test func pathFallbackAndMissingStatusAreObservableThroughRegistry() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home")
        let pathExecutable = try makeExecutable(named: "claude", in: root.appendingPathComponent("shell-path"))
        let shellPath = pathExecutable.deletingLastPathComponent().path
        let settings = AssistantSettings(defaults: UserDefaults(suiteName: "resolver-tests-\(UUID().uuidString)")!)
        let resolver = makeResolver(
            home: home,
            environment: ["PATH": ""],
            snapshot: LoginShellSnapshot(path: shellPath, commandPath: nil)
        )
        let registry = ProviderRegistry(settings: settings, executableResolver: resolver)

        let resolved = await registry.resolvedExecutable(for: .claude)
        #expect(resolved?.url == pathExecutable.standardizedFileURL)
        #expect(resolved?.source == .path)
        #expect(registry.environment(for: .claude)["PATH"] == shellPath)
        #expect(registry.status(.claude).isInstalled)

        let missingSettings = AssistantSettings(
            defaults: UserDefaults(suiteName: "resolver-tests-\(UUID().uuidString)")!)
        let missingResolver = makeResolver(
            home: home,
            environment: ["PATH": ""],
            snapshot: LoginShellSnapshot(path: "", commandPath: nil)
        )
        let missingRegistry = ProviderRegistry(settings: missingSettings, executableResolver: missingResolver)
        let missing = await missingRegistry.resolvedExecutable(for: .claude)
        #expect(missing == nil)
        #expect(!missingRegistry.status(.claude).isInstalled)
        #expect(missingRegistry.status(.claude).summary == "Not installed")
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("provider-resolver-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeExecutable(named name: String, in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let executable = directory.appendingPathComponent(name)
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        return executable
    }

    private func makeResolver(
        home: URL,
        environment: [String: String],
        snapshot: LoginShellSnapshot,
        version: String? = nil,
        lookupCounter: LockedCounter? = nil
    ) -> ProviderExecutableResolver {
        let rootPrefix = home.deletingLastPathComponent().standardizedFileURL.path + "/"
        return ProviderExecutableResolver(
            homeDirectory: home,
            environment: environment,
            shellLookup: { _ in
                lookupCounter?.increment()
                return snapshot
            },
            versionLookup: { _ in version },
            executableFileCheck: { path in
                path.hasPrefix(rootPrefix) && FileManager.default.isExecutableFile(atPath: path)
            }
        )
    }

    private func makeEnvironmentAwareResolver(
        home: URL,
        environment: [String: String],
        snapshot: LoginShellSnapshot,
        capturedPaths: CapturedPaths
    ) -> ProviderExecutableResolver {
        let rootPrefix = home.deletingLastPathComponent().standardizedFileURL.path + "/"
        return ProviderExecutableResolver(
            homeDirectory: home,
            environment: environment,
            shellLookup: { _ in snapshot },
            versionLookupWithEnvironment: { _, processEnvironment in
                capturedPaths.append(processEnvironment["PATH"] ?? "")
                return nil
            },
            executableFileCheck: { path in
                path.hasPrefix(rootPrefix) && FileManager.default.isExecutableFile(atPath: path)
            }
        )
    }
}

private final class LockedCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func increment() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

private final class CapturedPaths: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [String] = []

    func append(_ path: String) {
        lock.lock()
        paths.append(path)
        lock.unlock()
    }

    var values: [String] {
        lock.lock()
        defer { lock.unlock() }
        return paths
    }
}
