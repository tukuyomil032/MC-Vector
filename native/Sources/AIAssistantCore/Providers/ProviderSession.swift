// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained chat provider session contracts; removed delegation, slash commands and usage ledger. Not the original Droppy Code.
import Foundation

struct TurnInput: Sendable {
    var text: String
    /// Historical context for a replacement session, delivered before the current user message.
    var contextPrefix: String? = nil
    var onDeviceOverflowContext: String? = nil
    var images: [Attachment]
    var model: String?
    var effort: String?
    var fastMode = false
    var runtimeMode: RuntimeMode
    var interactionMode: InteractionMode
}

public struct SessionResumeRecovery: Sendable {
    let rebuild: @Sendable ([TimelineItem]) -> String
    let notice: String

    public init(rebuild: @escaping @Sendable ([TimelineItem]) -> String, notice: String) {
        self.rebuild = rebuild
        self.notice = notice
    }
}

package struct SessionConfiguration: Sendable {
    package var provider: ProviderKind
    package var executable: URL?
    var workingDirectory: URL
    var environment: [String: String]
    var resumeID: String? = nil
    var resumeAt: String? = nil
    var model: String? = nil
    var effort: String? = nil
    var fastMode = false
    var runtimeMode: RuntimeMode
    var interactionMode: InteractionMode
    package var toolPolicy: AssistantToolPolicy? = nil
    package var onDeviceTools: (any Sendable)? = nil
    var onDeviceServerName: String? = nil
    var onDeviceLocalizer: OnDeviceLocalizer? = nil
    var onDevicePolicy: (@MainActor @Sendable () -> AssistantToolPolicy)? = nil
}

enum ProviderEvent: Sendable {
    case sessionReady(sessionID: String)
    case turnStarted(providerTurnID: String?)
    case backgroundTasks([String])
    case messageDelta(id: String, text: String)
    case messageCompleted(id: String, text: String)
    case reasoningDelta(id: String, text: String)
    case reasoningCompleted(id: String, text: String)
    case toolStarted(id: String, call: ToolCall)
    case toolOutput(id: String, text: String)
    case toolUpdated(id: String, update: ToolUpdate)
    case planDelta(id: String, text: String)
    case planCompleted(id: String, markdown: String)
    case todos([TodoStep])
    case approval(ApprovalRequest)
    case question(QuestionRequest)
    case requestResolved(id: String)
    case usage(ContextUsage)
    case notice(Notice)
    case modeChanged(InteractionMode)
    case models([ModelOption], current: String?)
    case title(String)
    case assistantMessageID(String)
    case turnCompleted(status: TurnStatus, error: String?)
    case exited(error: String?)
}

struct ToolUpdate: Sendable {
    var title: String?
    var detail: String?
    var output: String?
    var status: ToolCall.Status?
    var exitCode: Int?
    var edits: [FileEdit]?
    var kind: ToolCall.Kind?
}

@MainActor
protocol ProviderSession: AnyObject {
    var onEvent: ((ProviderEvent) -> Void)? { get set }
    var isRunning: Bool { get }
    func start() async throws -> String
    func send(_ input: TurnInput) async throws
    func interrupt() async
    func resolveApproval(_ requestID: String, optionID: String)
    func answerQuestion(_ requestID: String, answers: [String: [String]])
    func stop()
}

enum ProviderError: LocalizedError {
    case notInstalled(ProviderKind)
    case notRunning
    case resumeSessionMissing
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled(let provider):
            "\(provider.displayName) CLI was not found. Set its executable path in Settings."
        case .notRunning: "The provider session is not running."
        case .resumeSessionMissing: "The provider could not find the earlier conversation."
        case .failed(let message): message
        }
    }
}
