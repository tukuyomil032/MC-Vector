// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): conversation history coverage (resume fallback and title generation). Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

private struct RestoredHistory: ThreadPersistence {
    let document: ThreadDocument

    func loadDocument(threadID: UUID) async -> ThreadDocument? {
        document.threadID == threadID ? document : nil
    }

    func saveDocument(_ document: ThreadDocument) async {}
    func saveThread(_ thread: ChatThread) async {}
}

@MainActor
final class TitleTestProvider: ProviderSession {
    var onEvent: ((ProviderEvent) -> Void)?
    var isRunning = true
    private(set) var sent = 0

    func start() async throws -> String { "title-test" }
    func send(_ input: TurnInput) async throws { sent += 1 }
    func interrupt() async {}
    func resolveApproval(_ requestID: String, optionID: String) {}
    func answerQuestion(_ requestID: String, answers: [String: [String]]) {}
    func stop() { isRunning = false }
}

extension ChatRuntimeTests {
    @MainActor
    final class ResumeTestSession: ProviderSession {
        var onEvent: ((ProviderEvent) -> Void)?
        var isRunning = false
        var inputs: [TurnInput] = []
        var stopped = false
        let startupError: ProviderError?

        init(startupError: ProviderError?) { self.startupError = startupError }

        func start() async throws -> String {
            if let startupError { throw startupError }
            isRunning = true
            return "replacement"
        }

        func send(_ input: TurnInput) async throws { inputs.append(input) }
        func interrupt() async {}
        func resolveApproval(_ requestID: String, optionID: String) {}
        func answerQuestion(_ requestID: String, answers: [String: [String]]) {}
        func stop() {
            stopped = true
            isRunning = false
        }
    }

    @Test func onDeviceReopenAndRewindBuildContextFromKeptEntries() async throws {
        var thread = ChatThread(provider: .appleIntelligence, model: nil, effort: nil, runtimeMode: .supervised)
        thread.hasCustomTitle = true
        thread.providerSessionID = "obsolete"
        thread.providerResumeAt = "obsolete-anchor"
        var kept = TurnRecord(index: 0)
        kept.status = .completed
        let keptAnswer = TimelineItem(
            turnID: kept.id, content: .assistant(AssistantMessage(text: "The server is running.")))
        var executed = ToolCall(kind: .mcp, title: "Create a backup")
        executed.finish(.completed)
        let action = TimelineItem(turnID: kept.id, content: .tool(executed))
        var document = ThreadDocument(threadID: thread.id)
        document.turns = [kept]
        document.items = [keptAnswer, action]

        let model = AssistantModel(threads: [thread], threadPersistence: RestoredHistory(document: document))
        let reopened = ResumeTestSession(startupError: nil)
        let rewound = ResumeTestSession(startupError: nil)
        var configurations: [SessionConfiguration] = []
        model.providerSessionFactory = {
            configurations.append($0)
            return configurations.count == 1 ? reopened : rewound
        }
        let runtime = model.runtime(for: thread.id)
        runtime.draft.text = "What happened to the backup?"
        runtime.send()
        for _ in 0..<100 where reopened.inputs.isEmpty {
            try await Task.sleep(for: .milliseconds(10))
        }

        let expected = ContextRebuilder.prompt(from: document.items, characterBudget: 2_500)
        let reopenedInput = try #require(reopened.inputs.first)
        #expect(reopenedInput.contextPrefix == expected)
        #expect(reopenedInput.onDeviceOverflowContext == expected)
        #expect(expected.contains("Tool already executed. Do not rerun: Create a backup"))
        #expect(reopenedInput.contextPrefix?.contains(reopenedInput.text) == false)
        #expect(runtime.thread?.providerSessionID == nil)

        reopened.onEvent?(.messageCompleted(id: "discarded", text: "This response will be removed."))
        reopened.onEvent?(.turnCompleted(status: .completed, error: nil))
        let replacedTurn = try #require(runtime.turns.last?.id)
        try await runtime.resend(
            replacedTurn, text: "What are the recent backups?", attachments: [], restoreFiles: false)
        let rewoundInput = try #require(rewound.inputs.first)
        #expect(reopened.stopped)
        #expect(configurations.count == 2)
        #expect(configurations.allSatisfy { $0.resumeID == nil && $0.resumeAt == nil })
        #expect(rewoundInput.contextPrefix == expected)
        #expect(rewoundInput.onDeviceOverflowContext == expected)
        #expect(rewoundInput.text == "What are the recent backups?")
        #expect(!runtime.entries.contains { $0.id == "discarded" })
        #expect(runtime.thread?.providerSessionID == nil)

        rewound.onEvent?(.turnCompleted(status: .completed, error: nil))
        runtime.draft.text = "When was it taken?"
        runtime.send()
        for _ in 0..<100 where rewound.inputs.count < 2 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(rewound.inputs.count == 2)
        #expect(rewound.inputs.last?.contextPrefix == nil)
        #expect(rewound.inputs.last?.onDeviceOverflowContext?.contains(rewoundInput.text) == true)
        await runtime.close()
    }

    @Test func onDeviceApprovalKeepsHostDecisionWhenCLIPolicyDisagrees() {
        let thread = ChatThread(provider: .appleIntelligence, model: nil, effort: nil, runtimeMode: .supervised)
        let model = AssistantModel(
            toolPolicy: AssistantToolPolicy(permissions: ["start_server": .auto]),
            persistenceEnabled: false, threads: [thread])
        let runtime = model.runtime(for: thread.id)
        let request = ApprovalRequest(
            id: "on-device-start", kind: .tool, title: "Start server",
            options: [.init(id: "approve", title: "Approve", role: .approve)],
            toolName: "mcp__mcvector__start_server", toolInput: .object([:]))

        runtime.handle(.approval(request))

        #expect(runtime.approvals.map(\.id) == [request.id])
    }

    @Test(arguments: [ProviderKind.codex, .claude])
    func missingResumeSessionStartsFreshWithContextBeforeCurrentMessage(provider: ProviderKind) async throws {
        var thread = ChatThread(provider: provider, model: nil, effort: nil, runtimeMode: .supervised)
        thread.providerSessionID = "missing"
        thread.providerResumeAt = "old-anchor"
        let model = AssistantModel(
            persistenceEnabled: false,
            threads: [thread],
            resumeRecovery: SessionResumeRecovery(
                rebuild: { items in
                    items.compactMap {
                        if case .assistant(let message) = $0.content { message.text } else { nil }
                    }.joined(separator: "\n")
                },
                notice: "Continued from the earlier conversation"))
        let missing = ResumeTestSession(startupError: .resumeSessionMissing)
        let replacement = ResumeTestSession(startupError: nil)
        var attempts: [SessionConfiguration] = []
        model.providerSessionFactory = {
            attempts.append($0)
            return $0.resumeID == nil ? replacement : missing
        }
        let runtime = model.runtime(for: thread.id)
        runtime.handle(.messageCompleted(id: "saved", text: "A saved answer."))
        runtime.draft.text = "New question"
        runtime.send()
        for _ in 0..<100 where replacement.inputs.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(attempts.map(\.resumeID) == ["missing", nil])
        #expect(attempts.map(\.resumeAt) == ["old-anchor", nil])
        #expect(missing.inputs.isEmpty)
        #expect(missing.stopped)
        let input = try #require(replacement.inputs.first)
        #expect(input.contextPrefix == "A saved answer.")
        #expect(input.text == "New question")
        #expect(replacement.inputs.count == 1)
        #expect(model.thread(thread.id)?.providerSessionID == "replacement")
        #expect(model.thread(thread.id)?.needsContextRebuild == false)
        #expect(
            runtime.entries.contains {
                guard case .notice(let notice) = $0.item.content else { return false }
                return notice.level == .info && notice.message == "Continued from the earlier conversation"
            })
        await runtime.close()
    }

    @Test func unrelatedResumeErrorDoesNotRetryOrClearStoredSession() async throws {
        var thread = ChatThread(provider: .codex, model: nil, effort: nil, runtimeMode: .supervised)
        thread.providerSessionID = "still-valid"
        let model = AssistantModel(
            persistenceEnabled: false,
            threads: [thread],
            resumeRecovery: SessionResumeRecovery(rebuild: { _ in "context" }, notice: "Continued"))
        let failed = ResumeTestSession(startupError: .failed("Permission denied"))
        var attempts = 0
        model.providerSessionFactory = { _ in
            attempts += 1
            return failed
        }
        let runtime = model.runtime(for: thread.id)
        runtime.draft.text = "Continue"
        runtime.send()
        for _ in 0..<100 where runtime.isRunning {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(attempts == 1)
        #expect(failed.inputs.isEmpty)
        #expect(model.thread(thread.id)?.providerSessionID == "still-valid")
        #expect(
            runtime.entries.contains {
                guard case .notice(let notice) = $0.item.content else { return false }
                return notice.level == .error && notice.message == "Permission denied"
            })
        await runtime.close()
    }

    @Test(arguments: [false, true])
    func firstCompletedTurnGeneratesTitleOnceUnlessRenamed(customTitle: Bool) async throws {
        let (model, runtime) = try await runtime()
        let provider = TitleTestProvider()
        runtime.observe(provider)
        var requests: [String] = []
        model.titleGenerator = { message, _ in
            requests.append(message)
            return "Village spawn"
        }
        if customTitle { model.rename(runtime.threadID, to: "My title") }

        for (index, text) in ["Find the village", "Set the spawn"].enumerated() {
            runtime.draft.text = text
            runtime.send()
            for _ in 0..<100 where provider.sent <= index {
                try await Task.sleep(for: .milliseconds(10))
            }
            try #require(provider.sent == index + 1)
            #expect(requests.count == (index == 1 && !customTitle ? 1 : 0))
            provider.onEvent?(.turnCompleted(status: .completed, error: nil))
            for _ in 0..<100 where runtime.isGeneratingTitle {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        #expect(requests == (customTitle ? [] : ["Find the village"]))
        #expect(runtime.thread?.title == (customTitle ? "My title" : "Village spawn"))
    }

    @Test func titleGenerationPreservesARenameThatHappensDuringTheRequest() async throws {
        let (model, runtime) = try await runtime()
        let provider = TitleTestProvider()
        runtime.observe(provider)
        let threadID = runtime.threadID
        model.titleGenerator = { [weak model] _, _ in
            model?.rename(threadID, to: "My title")
            return "Generated title"
        }
        runtime.draft.text = "Find the village"
        runtime.send()
        for _ in 0..<100 where provider.sent == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(provider.sent == 1)
        provider.onEvent?(.turnCompleted(status: .completed, error: nil))
        for _ in 0..<100 where runtime.isGeneratingTitle {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(runtime.thread?.title == "My title")
    }
}
