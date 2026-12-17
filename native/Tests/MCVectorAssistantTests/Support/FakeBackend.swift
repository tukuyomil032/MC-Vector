// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCPKit
import MCVectorCore
import Synchronization

@testable import MCVectorAssistant

/// An in-memory stand-in for the MC-Vector core: files, plugins and servers with no network.
final class FakeBackend: AssistantBackend, @unchecked Sendable {
    struct Failure: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let lock = NSLock()
    private var state = State()

    struct State {
        var managementCalls: [String] = []
        var managementArguments: [String: MCPValue] = [:]
        var managementResults: [String: MCPValue] = [:]
        var managementFailures: Set<String> = []
        var versions: [PluginVersionRecord] = []
        var preparedVersionIDs: [String?] = []
        var profile = ServerProfile(
            id: "srv", name: "Survival", profileName: nil, groupName: nil, version: "1.21.4", software: "Paper",
            port: 25565, memoryMb: 2048, path: "/servers/srv", status: "stopped", javaPath: nil,
            unavailableReason: nil, notifyOnHighCpu: false, notifyHighCpuThreshold: nil
        )
        var files: [String: TextDocumentInfo] = [
            "server.properties": TextDocumentInfo(
                text: "#Minecraft server properties\nmax-players=20\nmotd=Hello\n", hasBom: false, lineEnding: .lf,
                mixedLineEndings: false
            )
        ]
        var installed: [InstalledPlugin] = []
        var searchPages: [PluginSource: [PluginProjectRecord]] = [:]
        var failingSources: Set<PluginSource> = []
        var projectRecords: [String: PluginProjectRecord] = [:]
        var failingProjectLookups: Set<String> = []
        var projectLookups: [String] = []
        var serverPropertiesFailure: (code: String, message: String)?
        var readTextFailure: (code: String, message: String)?
        var prepared: PluginInstallPreview?
        var executeResult = PluginInstallResult(serverId: "srv", installedFileNames: [])
        var sentCommands: [String] = []
        var writes: [String] = []
        var savedUpdates: [PropertyUpdate] = []
        var executed: [(String, [String])] = []
        var uninstalled: [String] = []
        var createdInputs: [NewServerInput] = []
        var searchInputs: [PluginSearchInput] = []
    }

    func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }

    func management(_ name: String, id: String, arguments: ToolArguments) async throws -> MCPValue {
        withState {
            $0.managementCalls.append(name)
            $0.managementArguments[name] = .object(arguments.values)
        }
        if withState({ $0.managementFailures.contains(name) }) { throw Failure(message: "Failed \(name)") }
        return withState { $0.managementResults[name] ?? .bool(true) }
    }

    func pluginVersions(project: PluginProject, software: String) async throws -> [PluginVersionRecord] {
        withState { $0.versions }
    }
    func pluginUpdates(id: String) async throws -> [InstalledPlugin] { withState { $0.installed } }

    func serverProfile(id: String) async throws -> ServerProfile {
        let profile = withState { $0.profile }
        guard profile.id == id else { throw Failure(message: "no such server") }
        return profile
    }

    func serverProperties(id: String) async throws -> [PropertyEntry] {
        if let failure = withState({ $0.serverPropertiesFailure }) {
            throw CoreError(code: failure.code, message: failure.message, retryable: false)
        }
        let text = withState { $0.files["server.properties"]?.text ?? "" }
        return text.split(separator: "\n").compactMap { line in
            guard !line.hasPrefix("#"), let separator = line.firstIndex(of: "=") else { return nil }
            return PropertyEntry(key: String(line[..<separator]), value: String(line[line.index(after: separator)...]))
        }
    }

    func saveServerProperties(id: String, updates: [PropertyUpdate]) async throws -> SavePropertiesResult {
        withState { $0.savedUpdates = updates }
        let port = updates.first { $0.key == "server-port" }.flatMap { UInt16($0.value) }
        return SavePropertiesResult(portChangedTo: port)
    }

    func readText(id: String, relative: String) async throws -> TextDocumentInfo {
        if let failure = withState({ $0.readTextFailure }) {
            throw CoreError(code: failure.code, message: failure.message, retryable: false)
        }
        guard let document = withState({ $0.files[relative] }) else { throw Failure(message: "missing file") }
        return document
    }

    func writeText(id: String, relative: String, document: TextDocumentInfo) async throws {
        withState {
            $0.files[relative] = document
            $0.writes.append(relative)
        }
    }

    func pluginSupport(software: String) -> PluginServerSupport {
        software == "Vanilla"
            ? PluginServerSupport(sources: [], targetDirectory: "", loader: "")
            : PluginServerSupport(sources: [.modrinth, .hangar, .spiget], targetDirectory: "plugins", loader: "paper")
    }

    func searchPlugins(_ input: PluginSearchInput) async throws -> PluginSearchPage {
        withState { $0.searchInputs.append(input) }
        if withState({ $0.failingSources.contains(input.source) }) { throw Failure(message: "\(input.source) is down") }
        let items = withState { $0.searchPages[input.source] ?? [] }
        return PluginSearchPage(items: items, total: UInt64(items.count))
    }

    func pluginProjectRecord(project: PluginProject) async throws -> PluginProjectRecord {
        let id = PluginReference(project: project).id
        withState { $0.projectLookups.append(id) }
        if withState({ $0.failingProjectLookups.contains(id) }) {
            throw Failure(message: "project lookup failed")
        }
        guard let record = withState({ $0.projectRecords[id] }) else {
            throw Failure(message: "project record is missing")
        }
        return record
    }

    func installedPlugins(id: String) async throws -> [InstalledPlugin] { withState { $0.installed } }

    func preparePluginInstall(id: String, project: PluginProject, versionID: String?) async throws
        -> PluginInstallPreview
    {
        withState { $0.preparedVersionIDs.append(versionID) }
        guard let prepared = withState({ $0.prepared }) else { throw Failure(message: "cannot prepare") }
        return prepared
    }

    func executePluginInstall(token: String, confirmedDependencyIDs: [String]) async throws -> PluginInstallResult {
        withState { $0.executed.append((token, confirmedDependencyIDs)) }
        return withState { $0.executeResult }
    }

    func uninstallPlugin(id: String, fileName: String) async throws { withState { $0.uninstalled.append(fileName) } }

    func sendCommand(id: String, command: String) async throws { withState { $0.sentCommands.append(command) } }

    func softwareOptions() -> [SoftwareOption] {
        [
            SoftwareOption(name: "Paper", group: .standard, automaticJar: true),
            SoftwareOption(name: "Vanilla", group: .standard, automaticJar: true),
        ]
    }

    func isValidServerName(_ name: String) -> Bool {
        !name.isEmpty && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
    }

    func createServer(_ input: NewServerInput) async throws -> CreatedServerInfo {
        withState { $0.createdInputs.append(input) }
        let profile = ServerProfile(
            id: "new-id", name: input.name, profileName: nil, groupName: nil, version: input.version,
            software: input.software, port: Int64(input.port), memoryMb: UInt64(input.memoryGb) * 1024,
            path: "/servers/new-id", status: "stopped", javaPath: nil, unavailableReason: nil,
            notifyOnHighCpu: false, notifyHighCpuThreshold: nil
        )
        return CreatedServerInfo(server: profile, jarInstalled: true)
    }
}

/// A server process the tests drive by hand.
@MainActor
final class FakeServerControl: ServerControl {
    var isRunning = false
    var onlinePlayers: Int? = 3
    var lines: [String] = []
    var calls: [String] = []

    func start() async throws {
        calls.append("start")
        isRunning = true
    }
    func stop() async throws {
        calls.append("stop")
        isRunning = false
    }
    func restart() async throws {
        calls.append("restart")
        isRunning = true
    }
    func recentLogLines(limit: Int) -> [String] { Array(lines.suffix(limit)) }
}

/// A plugin search record with the fields the tools show.
func pluginRecord(
    project: PluginProject,
    name: String,
    downloads: UInt64 = 1000,
    compatibility: PluginCompatibility = .compatible,
    summary: String = "A plugin.",
    iconURL: String? = "https://example.test/icon.png"
) -> PluginProjectRecord {
    let source: PluginSource = {
        switch project {
        case .modrinth: .modrinth
        case .hangar: .hangar
        case .spiget: .spiget
        }
    }()
    return PluginProjectRecord(
        id: "p", slug: "slug", name: name, author: "author", summary: summary,
        iconUrl: iconURL,
        downloads: downloads, compatibility: compatibility, projectUrl: "https://example.test/\(name)", source: source,
        project: project, supportedVersions: ["1.21.4"]
    )
}

func installPreview(
    token: String? = "token",
    policy: PluginInstallPolicy = .confirm(unknownCompatibility: false, unverifiedDownloads: false),
    artifacts: [PluginArtifactPreview], missing: [String] = [], externalUrl: String? = nil
) -> PluginInstallPreview {
    PluginInstallPreview(
        token: token, expiresInSeconds: 600, serverId: "srv", serverVersion: "1.21.4", serverSoftware: "Paper",
        targetDirectory: "plugins", artifacts: artifacts, missingDependencyIds: missing, externalUrl: externalUrl,
        requiresUnverifiedDownloads: false, policy: policy
    )
}

func artifact(id: String, title: String, version: String, fileName: String, dependency: Bool = false)
    -> PluginArtifactPreview
{
    PluginArtifactPreview(
        id: id, project: .modrinth(projectId: id), title: title, version: version, fileName: fileName,
        installedFileName: nil, dependency: dependency, verified: true, compatibility: .compatible,
        supportedVersions: ["1.21.4"]
    )
}

/// Runs one tool by name with JSON-ish arguments and returns its result.
func call(_ tools: [MCPTool], _ name: String, _ arguments: MCPValue = .object([:])) async throws -> MCPToolResult {
    guard let tool = tools.first(where: { $0.name == name }) else {
        throw FakeBackend.Failure(message: "tool \(name) is not registered")
    }
    return try await tool.handler(arguments)
}
