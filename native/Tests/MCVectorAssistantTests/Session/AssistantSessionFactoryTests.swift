// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import AIAssistantCore
@testable import MCVectorAssistant

@MainActor
struct AssistantSessionFactoryTests {
    @MainActor private struct Harness {
        let root: URL
        let suite: String
        let settings: AssistantSettings
        let store: ConversationStore
        let backend: FakeBackend
        let factory: AssistantSessionFactory

        init(localizer: @escaping MCVectorAssistantLocalizer = { key, _ in key }) throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(
                "assistant-session-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            suite = "assistant-session-\(UUID().uuidString)"
            settings = AssistantSettings(defaults: UserDefaults(suiteName: suite)!)
            store = ConversationStore(rootDirectory: root)
            backend = FakeBackend()
            factory = AssistantSessionFactory(
                settings: settings, store: store, backend: backend, localizer: localizer)
        }

        func cleanUp() {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
    }

    @Test func aSessionServesTheToolsOverLoopbackWithItsOwnBearerToken() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        harness.settings.setPermission(.forbidden, for: "send_command")
        let session = try await harness.factory.startSession(
            serverID: "srv", serverName: "Survival", control: FakeServerControl())

        let policy = try #require(session.model.toolPolicy)
        #expect(policy.disableBuiltInTools)
        #expect(policy.permissions["send_command"] == .forbidden)
        #expect(policy.instructions.contains("\"Survival\""))
        guard case .http(let name, let url, let headers)? = policy.mcpServers.first else {
            Issue.record("expected an http server")
            return
        }
        #expect(name == "mcvector")
        #expect(url.hasPrefix("http://127.0.0.1:"))
        let authorization = try #require(headers["Authorization"])
        #expect(authorization.hasPrefix("Bearer ") && authorization.count > 20)
        #expect(session.model.previewProvider is MCVectorPreviewProvider)
        #expect(session.serverID == "srv")

        let tools = try await rpc(url: url, token: String(authorization.dropFirst(7)), method: "tools/list")
        let names =
            (tools["result"] as? [String: Any])?["tools"].flatMap { $0 as? [[String: Any]] }?.compactMap {
                $0["name"] as? String
            } ?? []
        #expect(Set(names) == Set(MCVectorTools.toolNames.filter { $0 != "create_server" }))
        let unauthorized = try await rpc(url: url, token: "wrong", method: "tools/list", expectStatus: 401)
        #expect(unauthorized.isEmpty)

        await session.end()
        await session.end()
        await #expect(throws: (any Error).self) {
            _ = try await rpc(url: url, token: String(authorization.dropFirst(7)), method: "tools/list")
        }
    }

    /// The model can be switched within a conversation, so whoever it starts with, both kinds of
    /// tools are ready and Claude Code and Codex are always held to MC-Vector's own.
    @Test(arguments: [ProviderKind.claude, .codex, .appleIntelligence])
    func everyProviderHasItsToolsAfterASwitch(from first: ProviderKind) async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        harness.settings.defaultProvider = first
        let session = try await harness.factory.startSession(
            serverID: "srv", serverName: "Survival", control: FakeServerControl())

        for provider in [ProviderKind.claude, .codex, .appleIntelligence] {
            session.model.updateThread(session.threadID) { $0.provider = provider }
            let thread = try #require(session.model.thread(session.threadID))
            let config = await session.model.sessionConfiguration(for: thread)
            #expect(config.provider == provider)
            #expect(config.toolPolicy?.disableBuiltInTools == true)
            #expect(config.toolPolicy?.mcpServers.map(\.id) == [AssistantSessionFactory.mcpServerName])
            #if canImport(FoundationModels)
                if #available(macOS 26, *) { #expect(config.onDeviceTools is MCVectorOnDeviceTools) }
            #endif
        }
        await session.end()
    }

    @Test func appleIntelligenceKnowsTheServerAndTheLanguage() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        harness.settings.defaultProvider = .appleIntelligence

        let session = try await harness.factory.startSession(
            serverID: "srv", serverName: "Survival", control: FakeServerControl())
        // The on-device session names the server and speaks the app's language in its notices.
        #expect(session.model.onDeviceServerName == "Survival")
        #expect(session.model.onDeviceLocalizer != nil)
        let config = await session.model.sessionConfiguration(for: try #require(session.model.thread(session.threadID)))
        #expect(config.provider == .appleIntelligence)
        #expect(config.executable == nil)
        #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                #expect(config.onDeviceTools is MCVectorOnDeviceTools)
            }
        #else
            #expect(config.onDeviceTools == nil)
        #endif

        await session.end()
    }

    @Test func claudeAndCodexStillStartTheirMCPListenersAndBuildConfigs() async throws {
        for provider in [ProviderKind.claude, .codex] {
            let harness = try Harness()
            defer { harness.cleanUp() }
            harness.settings.defaultProvider = provider
            let session = try await harness.factory.startSession(serverID: "srv", control: nil)
            let policy = try #require(session.model.toolPolicy)
            #expect(policy.mcpServers.count == 1)
            #expect(policy.mcpServers.first?.id == AssistantSessionFactory.mcpServerName)
            #expect(
                await session.model.sessionConfiguration(for: try #require(session.model.thread(session.threadID)))
                    .toolPolicy == policy)
            await session.end()
        }
    }

    @Test func sessionLocalizerReachesCoreErrorsReturnedByItsTools() async throws {
        let harness = try Harness(localizer: { key, _ in
            key == "error.server.not_found" ? "App localized server error" : key
        })
        defer { harness.cleanUp() }
        harness.backend.withState {
            $0.serverPropertiesFailure = ("server.not_found", "Core English message")
        }
        let session = try await harness.factory.startSession(serverID: "srv", control: nil)

        let policy = try #require(session.model.toolPolicy)
        guard case .http(_, let url, let headers)? = policy.mcpServers.first,
            let authorization = headers["Authorization"]
        else {
            Issue.record("expected an http server")
            return
        }
        let reply = try await rpc(
            url: url, token: String(authorization.dropFirst(7)), method: "tools/call",
            params: ["name": "get_server_properties", "arguments": [:]])
        let result = try #require(reply["result"] as? [String: Any])
        #expect(result["isError"] as? Bool == true)
        let content = try #require(result["content"] as? [[String: Any]])
        #expect(content.first?["text"] as? String == "App localized server error")
        await session.end()
    }

    @Test func aChangedConversationIsSavedUnderItsServerAndCanBeRestored() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        let thread = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
        try await harness.store.saveThread(thread, serverID: "srv")
        let threadID = thread.id
        let session = try await harness.factory.startSession(serverID: "srv", control: nil, threadID: threadID)

        session.model.updateThread(threadID) {
            $0.title = "Set up homes"
            $0.providerSessionID = "provider-session"
        }
        await session.model.flushThreadPersistence()
        let saved = try await harness.store.listThreads(serverID: "srv")
        #expect(saved.first?.title == "Set up homes")
        #expect(try await harness.store.listThreads().isEmpty)
        await session.end()

        let restored = try await harness.factory.startSession(serverID: "srv", control: nil, threadID: threadID)
        #expect(restored.model.thread(threadID)?.providerSessionID == "provider-session")
        #expect(restored.model.selectedThreadID == threadID)
        await restored.end()

        await #expect(throws: AssistantSessionError.threadNotFound) {
            _ = try await harness.factory.startSession(serverID: "srv", control: nil, threadID: UUID())
        }
    }

    @Test func createServerBindsTheConversationAndMovesItToTheNewServer() async throws {
        let harness = try Harness()
        defer { harness.cleanUp() }
        var thread = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
        thread.title = "First server"
        try await harness.store.saveThread(thread, serverID: nil)
        let session = try await harness.factory.startSession(serverID: nil, control: nil, threadID: thread.id)
        let control = FakeServerControl()
        let created = CreatedServerIDs()
        session.onServerCreated = { info in
            created.ids.append(info.server.id)
            return control
        }
        let policy = try #require(session.model.toolPolicy)
        guard case .http(_, let url, let headers)? = policy.mcpServers.first,
            let authorization = headers["Authorization"]
        else {
            Issue.record("expected an http server")
            return
        }
        let token = String(authorization.dropFirst(7))
        #expect(policy.instructions.contains("create_server"))
        #expect(session.serverID == nil)

        let reply = try await rpc(
            url: url, token: token, method: "tools/call",
            params: [
                "name": "create_server",
                "arguments": ["name": "play", "software": "Paper", "version": "1.21.4"],
            ])
        let result = try #require(reply["result"] as? [String: Any])
        #expect(result["isError"] as? Bool != true)
        #expect(created.ids == ["new-id"])
        #expect(session.serverID == "new-id")
        #expect(try await harness.store.listThreads().isEmpty)
        #expect(try await harness.store.listThreads(serverID: "new-id").first?.title == "First server")

        // Later changes land in the new server's folder.
        session.model.updateThread(session.threadID) { $0.title = "Renamed" }
        let moved = try await eventually(
            until: { (thread: ChatThread) in thread.title == "Renamed" },
            { try await harness.store.listThreads(serverID: "new-id") })
        #expect(moved.count == 1)
        #expect(try await harness.store.listThreads().isEmpty)
        await session.end()
    }

    @Test func sessionErrorsAreMessagesFromTheAppsLocalizer() {
        let localizer: MCVectorAssistantLocalizer = { key, arguments in "\(key):\(arguments["reason"] ?? "-")" }
        #expect(
            AssistantSessionError.toolServerFailed("port").message(using: localizer)
                == "native.assistant.error.toolServer:port")
        #expect(
            AssistantSessionError.threadNotFound.message(using: localizer) == "native.assistant.error.threadNotFound:-")
        #expect(
            AssistantSessionError.storeFailed("disk").message(using: localizer)
                == "native.assistant.error.storeFailed:disk")
    }

    @Test func instructionsDescribeTheConversationsServer() {
        #expect(AssistantSessionFactory.instructions(serverName: nil, hasServer: true).contains("mcvector tools"))
        #expect(AssistantSessionFactory.instructions(serverName: "A", hasServer: true).contains("\"A\""))
        #expect(
            AssistantSessionFactory.instructions(serverName: nil, hasServer: false).contains("No server is selected"))
    }

    // MARK: Helpers

    private func eventually<T: Sendable>(
        until accept: @Sendable (T) -> Bool = { _ in true }, _ load: @Sendable () async throws -> [T]
    ) async throws -> [T] {
        var latest: [T] = []
        for _ in 0..<60 {
            latest = try await load()
            if let first = latest.first, accept(first) { return latest }
            try await Task.sleep(for: .milliseconds(50))
        }
        return latest
    }

    /// One JSON-RPC call over HTTP, after the initialize handshake. Returns the decoded reply.
    private func rpc(
        url urlString: String, token: String, method: String, params: [String: Any] = [:], expectStatus: Int = 200
    ) async throws -> [String: Any] {
        let url = try #require(URL(string: urlString))
        func post(_ body: [String: Any], session: String? = nil) async throws -> (Data, HTTPURLResponse) {
            var request = URLRequest(url: url, timeoutInterval: 10)
            request.httpMethod = "POST"
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
            if let session { request.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (data, response) = try await URLSession.shared.data(for: request)
            return (data, try #require(response as? HTTPURLResponse))
        }
        let initialize: [String: Any] = [
            "jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": [
                "protocolVersion": "2025-06-18", "capabilities": [:], "clientInfo": ["name": "test", "version": "1"],
            ],
        ]
        let (_, first) = try await post(initialize)
        if first.statusCode != 200 {
            #expect(first.statusCode == expectStatus)
            return [:]
        }
        let sessionID = first.value(forHTTPHeaderField: "Mcp-Session-Id")
        let (data, response) = try await post(
            ["jsonrpc": "2.0", "id": 2, "method": method, "params": params], session: sessionID)
        #expect(response.statusCode == expectStatus)
        return (try JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}

private final class CreatedServerIDs: @unchecked Sendable { var ids: [String] = [] }
