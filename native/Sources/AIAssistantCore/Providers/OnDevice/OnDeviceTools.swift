// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

#if canImport(FoundationModels)
    import FoundationModels
#endif

/// Runs one on-device tool call: asks for approval when the user's tool permissions say so,
/// reports it on the timeline, and serializes calls that change something.
@MainActor public final class OnDeviceToolHost {
    /// The arguments under the card, or nothing when there are none (as the CLIs show it).
    static func cardDetail(_ arguments: JSONValue) -> String? {
        if case .object(let fields) = arguments, fields.isEmpty { return nil }
        return arguments.prettyString
    }

    private var policy: AssistantToolPolicy
    private let onlyAsks: (String) async -> Bool
    private let emit: (ProviderEvent) -> Void
    private var pendingCalls: [String: String] = [:]
    private var approvals: [String: CheckedContinuation<Bool, Never>] = [:]
    private var mutationWaiters: [CheckedContinuation<Void, Never>] = []
    private var mutationInFlight = false
    private var turnID: UUID?
    private var callCount = 0
    private var request: String?
    /// The judgement of this turn's request; a turn is judged once, when it first tries a change.
    private var judgement: Task<Bool, Never>?
    private(set) var ranTool = false
    /// What this turn has read.
    private var readings: [String: String] = [:]
    /// What the first try of an answer read: the second try gets each of it once, without reading
    /// it or showing its card again.
    private var knownReadings: [String: String] = [:]

    init(
        policy: AssistantToolPolicy, onlyAsks: @escaping (String) async -> Bool = { _ in false },
        emit: @escaping (ProviderEvent) -> Void
    ) {
        self.policy = policy
        self.onlyAsks = onlyAsks
        self.emit = emit
    }

    /// `request` is the user's message: a turn that only asks something changes nothing.
    func beginTurn(policy: AssistantToolPolicy? = nil, request: String? = nil) {
        if let policy { self.policy = policy }
        self.request = request
        judgement = nil
        readings = [:]
        knownReadings = [:]
        turnID = UUID()
        callCount = 0
        ranTool = false
    }

    func prepareRetry() {
        endTurn()
        turnID = UUID()
    }

    /// The same question is about to be answered again with the reading tools only.
    func answerAgain() {
        prepareRetry()
        callCount = 0
        knownReadings = readings
    }

    func endTurn() {
        turnID = nil
        let pending = pendingCalls
        pendingCalls.removeAll()
        for (id, name) in pending {
            emit(.toolOutput(id: id, text: "The user declined \(name)."))
            emit(.toolUpdated(id: id, update: ToolUpdate(status: .declined)))
        }
        for id in Array(approvals.keys) {
            resolveApproval(id, optionID: "decline")
        }
    }

    func resolveApproval(_ id: String, optionID: String) {
        guard let continuation = approvals.removeValue(forKey: id) else { return }
        emit(.requestResolved(id: id))
        continuation.resume(returning: optionID == "approve")
    }

    /// Returns the text handed back to the model. A declined or denied call returns a short
    /// explanation instead of running `body`. An error becomes "Failed: <message>".
    /// Throws `OnDeviceGenerationError.onlyAsked` for a change in answer to a question, before the
    /// timeline or an approval card shows it.
    public func run(
        name: String, arguments: JSONValue, mutates: Bool,
        body: @escaping @Sendable () async throws -> String
    ) async throws -> String {
        let bareName = AssistantToolPolicy.bareToolName(name)
        let declined = "The user declined \(bareName)."
        guard let turnID, !Task.isCancelled else { return declined }
        let reading = "\(bareName) \(arguments.prettyString)"
        if !mutates, let text = knownReadings.removeValue(forKey: reading) { return text }
        guard callCount < 3 else { return "Tool limit reached for this turn." }
        callCount += 1
        if mutates, await isOnlyAQuestion() { throw OnDeviceGenerationError.onlyAsked }
        guard self.turnID == turnID, !Task.isCancelled else { return declined }

        let id = UUID().uuidString
        pendingCalls[id] = bareName
        emit(.toolStarted(id: id, call: ToolCall(kind: .mcp, title: bareName, detail: arguments.prettyString)))
        func finish(_ text: String, _ status: ToolCall.Status) -> String {
            pendingCalls.removeValue(forKey: id)
            // An interrupted or replaced turn no longer owns the timeline.
            if self.turnID == turnID {
                emit(.toolOutput(id: id, text: text))
                emit(.toolUpdated(id: id, update: ToolUpdate(status: status)))
            }
            return text
        }

        switch policy.permission(for: bareName) {
        case .forbidden:
            return finish("Permission denied for \(bareName).", .declined)
        case .approve, .alwaysConfirm:
            guard await requestApproval(id: id, name: bareName, arguments: arguments) else {
                return finish(declined, .declined)
            }
        case .auto:
            break
        }

        if mutates {
            if mutationInFlight {
                await withCheckedContinuation { mutationWaiters.append($0) }
            } else {
                mutationInFlight = true
            }
        }
        defer {
            if mutates {
                if mutationWaiters.isEmpty { mutationInFlight = false } else { mutationWaiters.removeFirst().resume() }
            }
        }
        guard self.turnID == turnID, !Task.isCancelled else { return finish(declined, .declined) }
        pendingCalls.removeValue(forKey: id)
        ranTool = true
        do {
            let text = try await body()
            if !mutates { readings[reading] = text }
            return finish(text, .completed)
        } catch {
            return finish("Failed: \(error.localizedDescription)", .failed)
        }
    }

    private func isOnlyAQuestion() async -> Bool {
        guard let request else { return false }
        let task = judgement ?? Task { await onlyAsks(request) }
        judgement = task
        return await task.value
    }

    private func requestApproval(id: String, name: String, arguments: JSONValue) async -> Bool {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled, turnID != nil else {
                    continuation.resume(returning: false)
                    return
                }
                approvals[id] = continuation
                emit(
                    .approval(
                        ApprovalRequest(
                            id: id, kind: .tool, title: name, detail: Self.cardDetail(arguments), reason: nil,
                            options: [
                                .init(id: "approve", title: "Approve", role: .approve),
                                .init(id: "decline", title: "Decline", role: .decline),
                            ],
                            toolName: name, toolInput: arguments, toolItemID: id)))
            }
        } onCancel: {
            Task { @MainActor in self.resolveApproval(id, optionID: "decline") }
        }
    }
}

#if canImport(FoundationModels)
    @available(macOS 26, *)
    public protocol OnDeviceToolProviding: Sendable {
        /// `readingOnly` leaves out every tool that changes something.
        @MainActor func tools(host: OnDeviceToolHost, readingOnly: Bool) -> [any Tool]
    }
#endif
