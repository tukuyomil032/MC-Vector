// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Tests for the model catalog fetched from the provider CLIs and cached in the settings. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor struct ProviderRegistryTests {
    private struct LoaderFailure: Error {}

    private let fetched = [
        ModelOption(id: "default", name: "Default (recommended)", efforts: ["low", "high"], isDefault: true),
        ModelOption(id: "opus", name: "Opus 5.5"),
    ]

    @Test func onDeviceStatusAndSessionDoNotDependOnTheCLI() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        environment.settings.setBinaryPath("/bin/sh", for: .appleIntelligence)
        environment.settings.rememberCatalog(fetched, for: .appleIntelligence)
        let registry = environment.makeRegistry { _, _, _ in
            Issue.record("Apple Intelligence attempted to fetch a CLI catalog")
            return self.fetched
        }

        #expect(registry.availableProviders.contains(.appleIntelligence))
        let initial = registry.status(.appleIntelligence)
        #expect(initial.executable == nil)
        #expect(initial.onDeviceAvailability != nil)
        #expect(initial.isAvailable == (initial.onDeviceAvailability == .available))
        #expect(!initial.isInstalled)
        let refreshed = registry.refreshOnDeviceAvailability()
        #expect(registry.status(.appleIntelligence) == refreshed)
        #expect(registry.status(.claude).onDeviceAvailability == nil)
        #expect(registry.status(.codex).onDeviceAvailability == nil)
        #expect(registry.executable(for: .appleIntelligence) == nil)
        #expect(await registry.resolvedExecutable(for: .appleIntelligence) == nil)
        #expect(registry.environment(for: .appleIntelligence).isEmpty)
        await registry.loadCatalog(.appleIntelligence, force: true)
        // One fixed entry, so the model list can offer it; no CLI catalog is ever loaded.
        #expect(registry.models(for: .appleIntelligence).map(\.id) == ["system"])

        let configuration = SessionConfiguration(
            provider: .appleIntelligence, executable: nil, workingDirectory: environment.root,
            environment: [:], runtimeMode: .supervised, interactionMode: .build)
        #expect(registry.makeSession(configuration: configuration) is FoundationModelsSession)
    }

    @Test func catalogComesFromTheProviderAndIsCachedInTheSettings() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let registry = environment.makeRegistry { _, _, _ in self.fetched }

        #expect(registry.models(for: .claude).map(\.id) == ["default", "opus", "sonnet", "haiku"])
        await registry.loadCatalog(.claude)

        #expect(registry.models(for: .claude) == fetched)
        #expect(environment.settings.cachedCatalog(for: .claude) == fetched)
        #expect(!registry.loadingCatalogs.contains(.claude))

        // The next launch starts from the cache before its own fetch answers.
        let nextLaunch = environment.makeRegistry { _, _, _ in throw LoaderFailure() }
        #expect(nextLaunch.models(for: .claude) == fetched)
    }

    @Test func aFailedFetchKeepsTheCachedCatalog() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        environment.settings.rememberCatalog(fetched, for: .codex)
        let registry = environment.makeRegistry { _, _, _ in throw LoaderFailure() }

        await registry.loadCatalog(.codex, force: true)

        #expect(registry.models(for: .codex) == fetched)
        #expect(!registry.loadingCatalogs.contains(.codex))
    }

    @Test func aFailedFetchWithoutCacheKeepsTheSeed() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let registry = environment.makeRegistry { _, _, _ in throw LoaderFailure() }

        await registry.loadCatalog(.claude)

        #expect(registry.models(for: .claude).map(\.id) == ["default", "opus", "sonnet", "haiku"])
        #expect(environment.settings.cachedCatalog(for: .claude) == nil)
    }

    @Test func aLiveCatalogIsFetchedOncePerLaunchUnlessForced() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let calls = CallCounter()
        let registry = environment.makeRegistry { _, _, _ in
            calls.count += 1
            return self.fetched
        }

        await registry.loadCatalog(.claude)
        await registry.loadCatalog(.claude)
        #expect(calls.count == 1)
        await registry.loadCatalog(.claude, force: true)
        #expect(calls.count == 2)
    }

    @Test func emptyAnswersNeverReplaceACatalog() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let registry = environment.makeRegistry { _, _, _ in [] }

        await registry.loadCatalog(.claude)

        #expect(registry.models(for: .claude).count == 4)
        #expect(environment.settings.cachedCatalog(for: .claude) == nil)
    }

    @Test func theLoaderReceivesTheResolvedExecutableAndProviderEnvironment() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let seen = SeenArguments()
        let registry = environment.makeRegistry { provider, executable, variables in
            seen.provider = provider
            seen.executable = executable
            seen.path = variables["PATH"]
            return self.fetched
        }

        await registry.loadCatalog(.codex)

        #expect(seen.provider == .codex)
        #expect(seen.executable == environment.codexExecutable.standardizedFileURL)
        #expect(seen.path == environment.executableDirectory.path)
    }

    @Test func codexNodePathIsCachedPerProviderAndRecheckInvalidatesIt() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let nodeDirectory = environment.root.appendingPathComponent("home/.local/bin")
        try FileManager.default.createDirectory(at: nodeDirectory, withIntermediateDirectories: true)
        let node = nodeDirectory.appendingPathComponent("node")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: node)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: node.path)
        let registry = environment.makeRegistry { _, _, _ in self.fetched }

        _ = await registry.resolvedExecutable(for: .codex)
        let codexPath = "\(environment.executableDirectory.path):\(nodeDirectory.path)"
        #expect(registry.environment(for: .codex)["PATH"] == codexPath)

        _ = await registry.resolvedExecutable(for: .claude)
        #expect(registry.environment(for: .claude)["PATH"] == environment.executableDirectory.path)

        try FileManager.default.removeItem(at: node)
        _ = await registry.resolvedExecutable(for: .codex)
        #expect(registry.environment(for: .codex)["PATH"] == codexPath)

        _ = await registry.resolvedExecutable(for: .codex, forceRefresh: true)
        #expect(registry.environment(for: .codex)["PATH"] == environment.executableDirectory.path)
        #expect(registry.environment(for: .claude)["PATH"] == environment.executableDirectory.path)
    }

    @Test func claudeModelsParseTheInitializeReply() {
        let reply: JSONValue = [
            "models": [
                [
                    "value": "default", "displayName": "Default (recommended)", "description": "Opus 5.5",
                    "supportedEffortLevels": ["low", "high"], "supportsFastMode": true,
                ],
                ["value": "haiku", "displayName": "Haiku 5.5"],
            ]
        ]
        let models = ClaudeSession.models(reply)
        #expect(models.map(\.id) == ["default", "haiku"])
        #expect(models[0].isDefault)
        #expect(models[0].efforts == ["low", "high"])
        #expect(models[0].fastTier == "fast")
        #expect(models[0].detail == "Opus 5.5")
        #expect(!models[1].isDefault)
    }

    @Test func claudeCatalogLoaderReadsTheInitializeReplyOfTheCLI() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let script = environment.executableDirectory.appendingPathComponent("fake-claude")
        let reply =
            #"{"type":"control_response","response":{"subtype":"success","request_id":"%s","response":{"models":[{"value":"default","displayName":"Default"},"#
            + #"{"value":"opus","displayName":"Opus 5.5"}]}}}"#
        try Data(
            "#!/bin/sh\nread line\nid=$(printf '%s' \"$line\" | sed -n 's/.*\"request_id\":\"\\([^\"]*\\)\".*/\\1/p')\nprintf '\(reply)\\n' \"$id\"\nsleep 2\n"
                .utf8
        ).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let models = try await ClaudeSession.loadModelCatalog(
            executable: script, directory: environment.root, environment: ["PATH": "/usr/bin:/bin"])

        #expect(models.map(\.id) == ["default", "opus"])
        #expect(models[1].name == "Opus 5.5")
    }

    @Test func claudeCatalogLoaderFailsWhenTheCLIStaysSilent() async throws {
        let environment = try Environment()
        defer { environment.cleanUp() }
        let script = environment.executableDirectory.appendingPathComponent("silent-claude")
        try Data("#!/bin/sh\nsleep 5\n".utf8).write(to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        await #expect(throws: ProviderError.self) {
            _ = try await ClaudeSession.loadModelCatalog(
                executable: script, directory: environment.root, environment: ["PATH": "/usr/bin:/bin"],
                timeout: .milliseconds(300)
            )
        }
    }

    @Test func codexModelListParsesIntoCatalogEntries() {
        let response: JSONValue = [
            "data": [
                [
                    "id": "gpt-x", "displayName": "GPT-X", "isDefault": true, "defaultReasoningEffort": "medium",
                    "supportedReasoningEfforts": [["reasoningEffort": "low"], ["reasoningEffort": "medium"]],
                ],
                ["id": "hidden", "hidden": true],
                ["id": "gpt-x"],
            ]
        ]
        let models = CodexSession.modelOptions(from: response)
        #expect(models.map(\.id) == ["gpt-x"])
        #expect(models[0].isDefault)
        #expect(models[0].efforts == ["low", "medium"])
        #expect(models[0].defaultEffort == "medium")
    }
}

private final class CallCounter: @unchecked Sendable { var count = 0 }

private final class SeenArguments: @unchecked Sendable {
    var provider: ProviderKind?
    var executable: URL?
    var path: String?
}

@MainActor private struct Environment {
    let root: URL
    let executableDirectory: URL
    let codexExecutable: URL
    let suiteName: String
    let settings: AssistantSettings

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("provider-registry-tests-\(UUID().uuidString)", isDirectory: true)
        executableDirectory = root.appendingPathComponent("bin", isDirectory: true)
        try FileManager.default.createDirectory(at: executableDirectory, withIntermediateDirectories: true)
        for name in ["claude", "codex"] {
            let url = executableDirectory.appendingPathComponent(name)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: url)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        codexExecutable = executableDirectory.appendingPathComponent("codex")
        suiteName = "provider-registry-tests-\(UUID().uuidString)"
        settings = AssistantSettings(defaults: UserDefaults(suiteName: suiteName)!)
    }

    func makeRegistry(_ loader: @escaping ProviderRegistry.CatalogLoader) -> ProviderRegistry {
        let directory = executableDirectory
        let rootPrefix = root.standardizedFileURL.path + "/"
        let resolver = ProviderExecutableResolver(
            homeDirectory: root.appendingPathComponent("home"),
            environment: ["PATH": directory.path],
            shellLookup: { _ in LoginShellSnapshot(path: directory.path, commandPath: nil) },
            versionLookup: { _ in nil },
            executableFileCheck: { path in
                path.hasPrefix(rootPrefix) && FileManager.default.isExecutableFile(atPath: path)
            }
        )
        return ProviderRegistry(settings: settings, executableResolver: resolver, catalogLoader: loader)
    }

    func cleanUp() {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: root)
    }
}
