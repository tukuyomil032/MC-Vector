// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCPKit
import Testing

@testable import AIAssistantCore
@testable import MCVector
@testable import MCVectorAssistant

struct AssistantSessionsTests {
    @Test func eachServerHasItsOwnConversation() {
        #expect(AssistantSessions.key(for: "a") == "a")
        #expect(AssistantSessions.key(for: "a") != AssistantSessions.key(for: "b"))
    }

    @Test func noServerUsesTheNewServerConversation() {
        #expect(AssistantSessions.key(for: nil) == AssistantSessions.unboundKey)
    }
    @MainActor @Test func switchingPreservesRunningSessionAndBackgroundActivity() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("assistant-history-\(UUID())")
        let store = ConversationStore(rootDirectory: root)
        let suite = "assistant-history-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let settings = AssistantSettings(defaults: defaults)
        let first = ChatThread(provider: .claude, model: nil, effort: nil, runtimeMode: .supervised)
        let second = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
        for thread in [first, second] {
            try await store.saveThread(thread, serverID: "srv")
        }
        let sessions = AssistantSessions(
            app: AppState(), runtime: ServerRuntime(feedback: FeedbackCenter()), settings: settings, store: store
        ) { serverID, _, control, savedID, newID, _ in
            var thread = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
            thread.id = newID
            if let savedID {
                thread = try #require(await store.loadThread(serverID: serverID, threadID: savedID))
            }
            let model = AssistantModel(settings: settings, persistenceEnabled: false, threads: [thread])
            return AssistantSession(
                model: model, runtime: model.runtime(for: thread.id), mcp: MCPServer(name: "test", version: "1"),
                binding: ServerBinding(serverID: serverID, control: control), hooks: SessionHooks())
        }

        await sessions.refreshThreads(for: "srv")
        sessions.ensureSession(for: "srv")
        let newID = try #require(sessions.selectedThreadID(for: "srv"))
        #expect(newID != first.id && newID != second.id)
        #expect(!sessions.threads(for: "srv").contains { $0.id == newID })

        sessions.open(threadID: first.id, for: "srv")
        let running = try await readySession(sessions)
        running.runtime.handle(.turnStarted(providerTurnID: "turn"))
        sessions.open(threadID: second.id, for: "srv")
        #expect(try await readySession(sessions).threadID == second.id)
        #expect(sessions.threads(for: "srv").first { $0.id == first.id }?.activity == .working)

        running.runtime.handle(
            .approval(
                .init(
                    id: "approve", kind: .tool, title: "Approval", detail: nil, reason: nil, options: [])))
        #expect(sessions.threads(for: "srv").first { $0.id == first.id }?.activity == .awaitingApproval)

        sessions.open(threadID: first.id, for: "srv")
        #expect(try await readySession(sessions) === running)
        await sessions.endAll()
    }

    @MainActor private func readySession(_ sessions: AssistantSessions) async throws -> AssistantSession {
        for _ in 0..<100 {
            if case .ready(let session) = sessions.state(for: "srv") { return session }
            try await Task.sleep(for: .milliseconds(10))
        }
        throw AssistantSessionError.threadNotFound
    }
}
