// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): added for the host's capture tooling (debug builds only). Not the original Droppy Code.

#if DEBUG
    import Foundation

    /// A conversation whose other side is a script: no AI is started or contacted. Everything
    /// the chat shows goes through the same events as a live one.
    @MainActor
    public final class CaptureConversation: ProviderSession {
        var onEvent: ((ProviderEvent) -> Void)?
        private(set) var isRunning = false
        private let onPrompt: @MainActor (CaptureConversation) -> Void
        private var answers: [String: CheckedContinuation<Bool, Never>] = [:]

        fileprivate init(onPrompt: @escaping @MainActor (CaptureConversation) -> Void) { self.onPrompt = onPrompt }

        // MARK: What the script says

        /// Writes a message a few letters at a time, as an AI's answer comes in.
        public func say(_ text: String, seconds: Double) async {
            let id = UUID().uuidString
            let letters = Array(text)
            for start in stride(from: 0, to: letters.count, by: 2) {
                onEvent?(.messageDelta(id: id, text: String(letters[start..<min(start + 2, letters.count)])))
                try? await Task.sleep(for: .seconds(seconds * 2 / Double(max(letters.count, 1))))
            }
            onEvent?(.messageCompleted(id: id, text: text))
        }

        /// Shows a tool at work until `work` is done.
        public func use(tool: String, title: String, work: () async throws -> Void) async {
            let id = UUID().uuidString
            onEvent?(.toolStarted(id: id, call: ToolCall(kind: .mcp, title: title, detail: tool)))
            do {
                try await work()
                onEvent?(.toolUpdated(id: id, update: ToolUpdate(status: .completed)))
            } catch {
                onEvent?(.toolUpdated(id: id, update: ToolUpdate(output: "\(error)", status: .failed)))
            }
        }

        /// Asks with the real approval card and waits for its button; true once approved.
        public func ask(tool: String, input: JSONValue) async -> Bool {
            let id = UUID().uuidString
            return await withCheckedContinuation { answer in
                answers[id] = answer
                onEvent?(
                    .approval(
                        ApprovalRequest(
                            id: id, kind: .tool, title: tool, detail: nil, reason: nil,
                            options: [
                                .init(id: "allow", title: "Approve", role: .approve),
                                .init(id: "deny", title: "Decline", role: .decline),
                            ],
                            toolName: tool, toolInput: input, toolItemID: nil)))
            }
        }

        public func finish() { onEvent?(.turnCompleted(status: .completed, error: nil)) }

        // MARK: ProviderSession

        func start() async throws -> String {
            isRunning = true
            return "capture"
        }

        func send(_ input: TurnInput) async throws {
            onEvent?(.turnStarted(providerTurnID: nil))
            onPrompt(self)
        }

        func resolveApproval(_ requestID: String, optionID: String) {
            answers.removeValue(forKey: requestID)?.resume(returning: optionID == "allow")
        }

        func interrupt() async {}
        func answerQuestion(_ requestID: String, answers: [String: [String]]) {}

        func stop() {
            isRunning = false
            for answer in answers.values { answer.resume(returning: false) }
            answers = [:]
        }
    }

    extension AssistantModel {
        /// Capture tooling: from now on a script answers this model's conversations, as Claude.
        /// Titles are not generated either, so nothing reaches an AI.
        public func answerForCapture(
            in thread: UUID, title: String, onPrompt: @escaping @MainActor (CaptureConversation) -> Void
        ) {
            titleGenerator = { _, _ in nil }
            providerSessionFactory = { _ in CaptureConversation(onPrompt: onPrompt) }
            rename(thread, to: title)
            updateThread(thread) {
                $0.provider = .claude
                $0.model = nil
                $0.effort = nil
            }
        }
    }
#endif
