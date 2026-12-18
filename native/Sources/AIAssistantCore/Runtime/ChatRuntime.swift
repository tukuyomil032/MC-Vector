// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Removed coding, projects, delegation, diffs and terminal; retained chat runtime, shared approval choices, and exported state/actions used by the assistant UI. Not the original Droppy Code.
import AppKit
import Foundation
import SwiftUI

/// One timeline row. A class, so a streaming row redraws without re-diffing the whole thread.
@MainActor
@Observable
public final class TimelineEntry: Identifiable {
    public enum Kind: Sendable {
        case user
        case assistant
        case reasoning
        case tool
        case plan
        case todos
        case notice
        case turnEnd
    }

    public nonisolated let id: String
    /// Fixed for the row's lifetime, so grouping never observes streaming content.
    public nonisolated let kind: Kind
    public nonisolated let turnID: UUID?
    public var item: TimelineItem

    init(_ item: TimelineItem) {
        id = item.id
        turnID = item.turnID
        kind =
            switch item.content {
            case .user: .user
            case .assistant: .assistant
            case .reasoning: .reasoning
            case .tool: .tool
            case .plan: .plan
            case .todos: .todos
            case .notice: .notice
            case .turnEnd: .turnEnd
            }
        self.item = item
    }
}

/// Entries compare by identity: a row observes its entry's content itself, so the same
/// object always means the same row, and a rebuilt timeline can skip the rows whose
/// entries it already shows.
extension TimelineEntry: Equatable {
    public nonisolated static func == (lhs: TimelineEntry, rhs: TimelineEntry) -> Bool {
        lhs === rhs
    }
}

/// A message from earlier in the chat that the next message talks about: shown as a
/// chip in the chat box, sent ahead of the typed words as a quote.
public struct ReplyQuote: Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var text: String

    public init(id: UUID = UUID(), text: String) {
        self.id = id
        self.text = text
    }

    public var excerpt: String {
        guard
            let line = text.split(separator: "\n", omittingEmptySubsequences: false).map({
                $0.trimmingCharacters(in: .whitespaces)
            }).first(where: { !$0.isEmpty })
        else { return "" }
        let collapsed = line.split(omittingEmptySubsequences: true, whereSeparator: { $0.isWhitespace }).joined(
            separator: " ")
        guard collapsed.count > 72 else { return collapsed }
        return String(collapsed.prefix(72)) + "…"
    }
}

extension ReplyQuote {
    /// A sent message read back into the quotes it led with and the words after them,
    /// the reverse of `ComposerDraft.outgoingText`: each `> ` block up to a blank line
    /// that no further `>` line follows. A leading slash command stays with the words.
    /// A message with no leading quote comes back whole.
    public nonisolated static func peel(_ text: String) -> (quotes: [ReplyQuote], body: String) {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var quotes: [ReplyQuote] = []
        var index = 0
        while index < lines.count, lines[index].hasPrefix(">") {
            var block: [String] = []
            while index < lines.count, lines[index].hasPrefix(">") {
                var line = lines[index].dropFirst()
                if line.hasPrefix(" ") { line = line.dropFirst() }
                block.append(String(line))
                index += 1
            }
            quotes.append(ReplyQuote(text: block.joined(separator: "\n")))
            // One blank line separates a block from the next; a blank line before the words stays for the trim below.
            if index + 1 < lines.count, lines[index].isEmpty, lines[index + 1].hasPrefix(">") {
                index += 1
            }
        }
        guard !quotes.isEmpty else { return ([], text) }
        var body = lines[index...].joined(separator: "\n")
        while body.hasPrefix("\n") { body.removeFirst() }
        return (quotes, body)
    }
}

public struct ComposerDraft: Equatable {
    public var text = ""
    public var attachments: [Attachment] = []
    public var quotes: [ReplyQuote] = []

    public init(text: String = "", attachments: [Attachment] = [], quotes: [ReplyQuote] = []) {
        self.text = text
        self.attachments = attachments
        self.quotes = quotes
    }

    public var isEmpty: Bool {
        attachments.isEmpty && !text.contains { !$0.isWhitespace }
    }

    /// What actually goes out: every quote as a markdown blockquote, a blank line, then
    /// the typed words.
    public var outgoingText: String {
        let body: String = {
            guard !quotes.isEmpty else { return text }
            let blocks = quotes.map { quote in
                quote.text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? ">" : "> " + $0 }
                    .joined(separator: "\n")
            }
            return blocks.joined(separator: "\n\n") + "\n\n" + text
        }()
        return body
    }
}

/// A prompt mid-edit (a queued follow-up, or a message already sent): which one, and its
/// text and files as edited so far. A class, so the rows watching which prompt is open
/// never re-render on keystrokes.
@MainActor
@Observable
public final class PromptEdit {
    public let id: UUID
    public var text: String
    public var attachments: [Attachment]

    public init(id: UUID, text: String, attachments: [Attachment]) {
        self.id = id
        self.text = text
        self.attachments = attachments
    }

    public var isEmpty: Bool {
        attachments.isEmpty && !text.contains { !$0.isWhitespace }
    }
}

enum RuntimePhase: Equatable {
    case idle
    case starting
    case running
}

/// Server-file preview supplied by an MCP approval; never reads the local checkout.
public struct ProposedChange: Identifiable, Equatable, Sendable {
    public var id: String
    public var requestID: String
    public var path: String
    public var before: String
    public var after: String
    public var summary: String

    public init(id: String, requestID: String, path: String, before: String, after: String, summary: String) {
        self.id = id
        self.requestID = requestID
        self.path = path
        self.before = before
        self.after = after
        self.summary = summary
    }
}

@MainActor @Observable
public final class ChatRuntime {
    public let threadID: UUID
    private weak var app: AppModel?
    public private(set) var entries: [TimelineEntry] = []
    public private(set) var turns: [TurnRecord] = []
    public private(set) var usage: ContextUsage?
    public private(set) var continuation: ThreadContinuation?
    private(set) var phase: RuntimePhase = .idle
    public private(set) var approvals: [ApprovalRequest] = []
    public private(set) var questions: [QuestionRequest] = []
    public private(set) var previews: [String: ApprovalPreview] = [:]
    public var proposedChanges: [ProposedChange] {
        approvals.compactMap { request in
            guard case .fileChange(let change)? = previews[request.id] else { return nil }
            return ProposedChange(
                id: request.id + ":" + change.path,
                requestID: request.id,
                path: change.path,
                before: change.before,
                after: change.after,
                summary: change.summary.isEmpty ? request.title : change.summary
            )
        }
    }
    public private(set) var backgroundTasks: [String] = []
    public private(set) var turnStartedAt: Date?
    public private(set) var isLoadingHistory = true
    public private(set) var isGeneratingTitle = false
    public private(set) var followUps: [FollowUpPrompt] = []
    public var followUpsCollapsed = false
    public var messageEdit: PromptEdit?
    public var followUpEdit: PromptEdit?
    public var draft = ComposerDraft()
    public var draftIsEmpty: Bool { draft.isEmpty }
    public private(set) var autoStartedTurnToken = 0
    @ObservationIgnored private var session: (any ProviderSession)?
    @ObservationIgnored private var onDeviceNeedsContext = true
    @ObservationIgnored private var sessionStart: Task<Void, Error>?
    @ObservationIgnored private var currentTurnID: UUID?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var flushTask: Task<Void, Never>?
    @ObservationIgnored private var pendingSend: FollowUpPrompt?
    /// Approval previews still being prepared, by request id.
    @ObservationIgnored private var previewTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var pendingDeltas: [String: (DeltaKind, String)] = [:]
    @ObservationIgnored private var saveRevision = 0
    @ObservationIgnored private var persistenceEnabled = true
    enum DeltaKind { case message, reasoning, toolOutput, plan }
    @ObservationIgnored private var persistence: (any ThreadPersistence)?
    @ObservationIgnored private var documentSaveChain: Task<Void, Never>?
    @ObservationIgnored private var titleTask: Task<Void, Never>?
    @ObservationIgnored private var isClosed = false
    init(threadID: UUID, app: AppModel, persistenceEnabled: Bool = true, persistence: (any ThreadPersistence)? = nil) {
        self.threadID = threadID
        self.app = app
        self.persistenceEnabled = persistenceEnabled
        self.persistence = persistence
        if !persistenceEnabled {
            isLoadingHistory = false
            return
        }
        loadTask = Task { [weak self] in
            let document: ThreadDocument
            if let persistence {
                document = await persistence.loadDocument(threadID: threadID) ?? ThreadDocument(threadID: threadID)
            } else {
                document = await Task.detached {
                    Storage.decodeDocument(threadID) ?? ThreadDocument(threadID: threadID)
                }.value
            }
            guard let self else { return }
            entries = document.items.map(TimelineEntry.init)
            turns = document.turns
            followUps = document.followUps
            usage = document.usage
            continuation = document.continuation
            isLoadingHistory = false
        }
    }
    public var thread: ChatThread? { app?.thread(threadID) }
    public var isRunning: Bool { phase != .idle }
    public var canQueue: Bool { isRunning }
    public var sentPrompts: [String] {
        entries.compactMap {
            if case .user(let message) = $0.item.content { return message.text }
            return nil
        }
    }
    public var hasSentPrompts: Bool { !sentPrompts.isEmpty }
    public var pendingPlanApproval: ApprovalRequest? { approvals.first { $0.kind == .plan } }
    func ensureLoaded() async { await loadTask?.value }
    func installContinuation(_ value: ThreadContinuation) async -> Bool {
        await ensureLoaded()
        guard entries.isEmpty, !isRunning else { return false }
        continuation = value
        scheduleSave()
        return true
    }
    public func send() {
        guard !isClosed, !draft.isEmpty, !isRunning else { return }
        let prompt = FollowUpPrompt(text: draft.outgoingText, attachments: draft.attachments)
        draft = ComposerDraft()
        phase = .starting
        Task {
            await ensureLoaded()
            await startTurn(prompt)
        }
    }
    public func queueDraftAsFollowUp() {
        guard !draft.isEmpty else { return }
        guard canQueue else {
            send()
            return
        }
        enqueueFollowUp(text: draft.outgoingText, attachments: draft.attachments)
        draft = ComposerDraft()
    }
    func enqueueFollowUp(text: String, attachments: [Attachment]) {
        let prompt = FollowUpPrompt(
            text: text.trimmingCharacters(in: .whitespacesAndNewlines), attachments: attachments)
        guard !prompt.isEmpty else { return }
        followUps.append(prompt)
        scheduleSave()
    }
    public func interruptAndSend() {
        guard !draft.isEmpty else {
            interrupt()
            return
        }
        pendingSend = FollowUpPrompt(text: draft.outgoingText, attachments: draft.attachments)
        draft = ComposerDraft()
        if isRunning { interrupt() } else { sendPending() }
    }
    public func sendFollowUpNow(_ id: UUID) {
        guard let index = followUps.firstIndex(where: { $0.id == id }) else { return }
        pendingSend = takeBundle(startingAt: index)
        if isRunning { interrupt() } else { sendPending() }
    }
    private func sendPending() {
        guard let prompt = pendingSend else { return }
        pendingSend = nil
        phase = .starting
        Task {
            await ensureLoaded()
            await startTurn(prompt)
        }
    }
    private func startTurn(_ prompt: FollowUpPrompt) async {
        guard !isClosed, let app, let thread else {
            phase = .idle
            return
        }
        var turn = TurnRecord(index: (turns.last?.index ?? -1) + 1)
        let item = TimelineItem(
            turnID: turn.id, content: .user(UserMessage(text: prompt.text, attachments: prompt.attachments)))
        turn.userItemID = item.id
        turns.append(turn)
        currentTurnID = turn.id
        turnStartedAt = .now
        entries.append(TimelineEntry(item))
        let firstSend = app.markThreadSent(threadID)
        app.updateThread(threadID) {
            $0.lastStatus = .running
            $0.updatedAt = .now
        }
        if firstSend { await flushPersistence() }
        guard !isClosed, currentTurnID == turn.id else { return }
        do {
            do {
                try await ensureSession()
            } catch ProviderError.resumeSessionMissing
                where thread.provider.usesExecutable && app.resumeRecovery != nil
            {
                guard !isClosed, currentTurnID == turn.id else { return }
                app.updateThread(threadID) {
                    $0.providerSessionID = nil
                    $0.providerResumeAt = nil
                    $0.needsContextRebuild = true
                }
                await app.flushThreadPersistence()
                guard !isClosed, currentTurnID == turn.id else { return }
                try await ensureSession()
            }
            guard !isClosed, currentTurnID == turn.id else { return }
            guard let session else { throw ProviderError.notRunning }
            phase = .running
            let forwarded = turns.count == 1 ? continuation : nil
            let outgoing = forwarded.map { $0.prompt + "\n\n" + prompt.text } ?? prompt.text
            let isOnDevice = thread.provider == .appleIntelligence
            let recovery = !isOnDevice && self.thread?.needsContextRebuild == true ? app.resumeRecovery : nil
            // The current prompt is sent separately, including on an overflow retry.
            let timeline: [TimelineItem] =
                isOnDevice || recovery != nil
                ? entries.compactMap { $0.turnID != turn.id ? $0.item : nil } : []
            let onDeviceContext =
                isOnDevice && !timeline.isEmpty
                ? ContextRebuilder.prompt(from: timeline, characterBudget: 2_500, recentLineLimit: 400) : nil
            let context =
                if isOnDevice {
                    onDeviceNeedsContext && !timeline.isEmpty ? onDeviceContext : nil
                } else {
                    recovery?.rebuild(timeline)
                }
            if isOnDevice { onDeviceNeedsContext = false }
            try await session.send(
                TurnInput(
                    text: outgoing, contextPrefix: context, onDeviceOverflowContext: onDeviceContext,
                    images: (forwarded?.attachments ?? []) + prompt.attachments, model: thread.model,
                    effort: thread.effort, fastMode: thread.fastMode, runtimeMode: thread.runtimeMode,
                    interactionMode: thread.interactionMode))
            if let recovery, !isClosed {
                app.updateThread(threadID) { $0.needsContextRebuild = false }
                handle(.notice(Notice(level: .info, message: recovery.notice)))
            }
        } catch {
            guard !isClosed, currentTurnID == turn.id else { return }
            if thread.provider == .appleIntelligence { stopSession() }
            handle(.notice(Notice(level: .error, message: error.localizedDescription)))
            finishTurn(.failed)
        }
        scheduleSave()
    }
    private func ensureSession() async throws {
        if let sessionStart {
            try await sessionStart.value
            return
        }
        guard !isClosed else { throw CancellationError() }
        guard session == nil, let app, let thread else { return }
        let task = Task {
            defer { if !Task.isCancelled { sessionStart = nil } }
            let configuration = await app.sessionConfiguration(for: thread)
            try Task.checkCancellation()
            let provider =
                app.providerSessionFactory?(configuration)
                ?? app.providers.makeSession(configuration: configuration)
            observe(provider)
            do {
                let id = try await provider.start()
                try Task.checkCancellation()
                app.updateThread(threadID) {
                    if thread.provider == .appleIntelligence {
                        $0.providerSessionID = nil
                        $0.providerResumeAt = nil
                        $0.needsContextRebuild = false
                    } else {
                        $0.providerSessionID = id
                    }
                }
            } catch {
                provider.onEvent = nil
                provider.stop()
                if !Task.isCancelled { session = nil }
                throw error
            }
        }
        sessionStart = task
        try await task.value
    }
    public func warmSession() {
        Task { [weak self] in
            guard let self, !isRunning else { return }
            // On-device sessions are created when sending, with context from the loaded timeline.
            guard thread?.provider != .appleIntelligence else { return }
            // Restore a saved CLI session on send, where an expired session can be recovered.
            if app?.resumeRecovery != nil, thread?.providerSessionID != nil { return }
            try? await ensureSession()
        }
    }
    func observe(_ provider: any ProviderSession) {
        session = provider
        provider.onEvent = { [weak self] in self?.handle($0) }
    }
    public func interrupt() {
        guard isRunning else { return }
        let interruptedTurn = currentTurnID
        Task { await session?.interrupt() }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            guard let self, isRunning, currentTurnID == interruptedTurn else { return }
            stopSession()
            finishTurn(.interrupted)
        }
    }
    public func stopSession() {
        if thread?.provider == .appleIntelligence { onDeviceNeedsContext = true }
        sessionStart?.cancel()
        sessionStart = nil
        session?.onEvent = nil
        session?.stop()
        session = nil
    }
    /// Stop the conversation permanently and drain persistence before the host can delete it.
    public func close() async {
        isClosed = true
        titleTask?.cancel()
        pendingSend = nil
        stopSession()
        if currentTurnID != nil { finishTurn(.interrupted) }
        await ensureLoaded()
        await flushPersistence()
    }
    public func takeBackRunningTurn() {
        guard draft.isEmpty, let turnID = currentTurnID, let turn = turns.first(where: { $0.id == turnID }),
            let itemID = turn.userItemID, let entry = entries.first(where: { $0.id == itemID }),
            case .user(let message) = entry.item.content
        else {
            interrupt()
            return
        }
        interrupt()
        Task {
            for _ in 0..<160 where isRunning { try? await Task.sleep(for: .milliseconds(50)) }
            guard !isRunning, draft.isEmpty else { return }
            guard let index = turns.firstIndex(where: { $0.id == turnID }) else { return }
            do { try await rewindConversation(at: index) } catch {
                handle(.notice(Notice(level: .error, message: error.localizedDescription)))
                return
            }
            draft.text = message.text
            draft.attachments = message.attachments
            scheduleSave()
        }
    }
    public func resend(_ turnID: UUID, text: String, attachments: [Attachment], restoreFiles: Bool) async throws {
        guard !isRunning, let index = turns.firstIndex(where: { $0.id == turnID }) else { return }
        try await rewindConversation(at: index)
        await startTurn(FollowUpPrompt(text: text, attachments: attachments))
    }
    private func rewindConversation(at index: Int) async throws {
        guard let app, let thread else { throw ProviderError.notRunning }
        switch thread.provider {
        case .codex:
            if let target = turns[index...].compactMap(\.providerTurnID).first {
                try await ensureSession()
                guard let codex = session as? CodexSession else { throw ProviderError.notRunning }
                let id = try await codex.rollback(from: target)
                app.updateThread(threadID) { $0.providerSessionID = id }
            } else if thread.providerSessionID != nil {
                throw ProviderError.failed("The message has no provider turn ID. Conversation kept.")
            }
        case .claude where index > 0:
            guard thread.providerSessionID != nil, let anchor = turns[index - 1].providerAnchor else {
                throw ProviderError.failed("Claude has no resume point before this message. Conversation kept.")
            }
            app.updateThread(threadID) { $0.providerResumeAt = anchor }
        case .claude, .appleIntelligence:
            app.updateThread(threadID) {
                $0.providerSessionID = nil
                $0.providerResumeAt = nil
            }
        }
        stopSession()
        let removed = Set(turns[index...].map(\.id))
        turns.removeSubrange(index...)
        entries.removeAll { $0.turnID.map(removed.contains) == true }
        messageEdit = nil
        app.updateThread(threadID) { $0.lastStatus = turns.last?.status }
        scheduleSave()
    }
    public func resolve(_ request: ApprovalRequest, option: ApprovalRequest.Option) {
        // An approval waits for the card's preview: preparing it can be part of the change (a
        // server upgrade's plan is made there), and an approval sent first found no plan.
        if option.role == .approve || option.role == .approveAlways,
            let pending = previewTasks.removeValue(forKey: request.id)
        {
            Task { @MainActor [weak self] in
                await pending.value
                self?.resolve(request, option: option)
            }
            return
        }
        previewTasks.removeValue(forKey: request.id)
        approvals.removeAll { $0.id == request.id }
        previews.removeValue(forKey: request.id)
        if request.kind == .plan, let itemID = request.toolItemID {
            setPlan(itemID, state: option.role == .approve || option.role == .approveAlways ? .accepted : .dismissed)
        }
        session?.resolveApproval(request.id, optionID: option.id)
    }

    /// Records explicit choices before either provider receives the approval resolution.
    public func resolveApproval(requestID: String, optionID: String, choices: ApprovalChoices? = nil) async {
        guard let request = approvals.first(where: { $0.id == requestID }),
            let option = request.options.first(where: { $0.id == optionID })
        else { return }
        if option.role == .approve || option.role == .approveAlways,
            let choices,
            let toolName = request.toolName,
            let arguments = request.toolInput
        {
            await app?.approvalChoiceStore.record(toolName: toolName, arguments: arguments, choices: choices)
        }
        resolve(request, option: option)
    }
    public func answer(_ request: QuestionRequest, answers: [String: [String]]) {
        questions.removeAll { $0.id == request.id }
        session?.answerQuestion(request.id, answers: answers)
    }
    public func implementPlan(_ entryID: String) {
        guard !isRunning else { return }
        setPlan(entryID, state: .accepted)
        app?.updateThread(threadID) { $0.interactionMode = .build }
        phase = .starting
        Task { await startTurn(FollowUpPrompt(text: "Implement the plan.")) }
    }
    public func dismissPlan(_ entryID: String) { setPlan(entryID, state: .dismissed) }
    private func setPlan(_ id: String, state: ProposedPlan.State) {
        guard let entry = entries.first(where: { $0.id == id }), case .plan(var plan) = entry.item.content else {
            return
        }
        plan.state = state
        entry.item.content = .plan(plan)
        scheduleSave()
    }
    private func approvalPreview(for request: ApprovalRequest) async -> ApprovalPreview? {
        guard let name = request.toolName, let input = request.toolInput else { return nil }
        let bareName = AssistantToolPolicy.bareToolName(name)
        if let previewProvider = app?.previewProvider {
            if let plugin = await previewProvider.pluginPreview(toolName: bareName, arguments: input) {
                return .plugin(plugin)
            }
            if let preview = await previewProvider.preview(toolName: bareName, arguments: input) {
                return preview
            }
        }
        if let json = input["preview"], let preview = ApprovalPreview(json: json) { return preview }

        let isPropertyUpdate = bareName == "update_server_properties"
        let isFileWrite = bareName == "write_config_file"
        guard isPropertyUpdate || isFileWrite,
            let before = input["before"]?.string,
            let after = input["after"]?.string
        else { return nil }
        let path = input["path"]?.string ?? (isPropertyUpdate ? "server.properties" : nil)
        guard let path, !path.hasPrefix("/"), !path.split(separator: "/").contains("..") else { return nil }
        return .fileChange(
            PreviewFileChange(
                path: path,
                before: before,
                after: after,
                summary: input["summary"]?.string ?? request.title
            ))
    }
    func handle(_ event: ProviderEvent) {
        guard !isClosed else { return }
        switch event {
        case .messageDelta(let id, let text): queueDelta(id, .message, text)
        case .reasoningDelta(let id, let text): queueDelta(id, .reasoning, text)
        case .planDelta(let id, let text): queueDelta(id, .plan, text)
        case .toolOutput(let id, let text): queueDelta(id, .toolOutput, text)
        case .messageCompleted(let id, let text): complete(id, content: .assistant(AssistantMessage(text: text)))
        case .reasoningCompleted(let id, let text): complete(id, content: .reasoning(ReasoningBlock(text: text)))
        case .planCompleted(let id, let text):
            complete(id, content: .plan(ProposedPlan(markdown: text, state: .proposed)))
        case .toolStarted(let id, let call): complete(id, content: .tool(call))
        case .toolUpdated(let id, let update):
            flushDeltas()
            guard let entry = entries.first(where: { $0.id == id }), case .tool(var call) = entry.item.content else {
                break
            }
            if let title = update.title { call.title = title }
            if let detail = update.detail { call.detail = detail }
            if let output = update.output { call.setOutput(output) }
            if let status = update.status { call.finish(status) }
            if let exitCode = update.exitCode { call.exitCode = exitCode }
            entry.item.content = .tool(call)
        case .approval(let request):
            var request = request
            if thread?.provider != .appleIntelligence,
                let name = request.toolName, name.hasPrefix("mcp__")
            {
                let bareName = AssistantToolPolicy.bareToolName(name)
                let permission =
                    app?.toolPolicy?.permission(for: name) ?? ToolPermission.defaultPermission(for: bareName)
                switch permission {
                case .auto:
                    if let option = request.options.first(where: { $0.role == .approve })
                        ?? request.options.first(where: { $0.role == .approveAlways })
                    {
                        session?.resolveApproval(request.id, optionID: option.id)
                    } else if let option = request.options.first(where: { $0.role == .decline })
                        ?? request.options.first(where: { $0.role == .cancel })
                    {
                        session?.resolveApproval(request.id, optionID: option.id)
                    }
                    return
                case .forbidden:
                    if let option = request.options.first(where: { $0.role == .decline })
                        ?? request.options.first(where: { $0.role == .cancel })
                    {
                        session?.resolveApproval(request.id, optionID: option.id)
                    }
                    return
                case .alwaysConfirm:
                    request.options.removeAll { $0.role == .approveAlways }
                case .approve:
                    break
                }
            }
            approvals.removeAll { $0.id == request.id }
            approvals.append(request)
            app?.threadNeedsAttention(threadID)
            previewTasks[request.id] = Task { @MainActor [weak self] in
                guard let self else { return }
                let preview = await approvalPreview(for: request)
                previewTasks.removeValue(forKey: request.id)
                guard approvals.contains(where: { $0.id == request.id }) else { return }
                previews[request.id] = preview
                scheduleSave()
            }
        case .question(let request):
            questions.removeAll { $0.id == request.id }
            questions.append(request)
            app?.threadNeedsAttention(threadID)
        case .requestResolved(let id):
            approvals.removeAll { $0.id == id }
            questions.removeAll { $0.id == id }
            previews.removeValue(forKey: id)
        case .models(let models, _):
            if let thread { app?.providers.updateCatalog(models, for: thread.provider) }
        case .usage(let value): usage = value
        case .backgroundTasks(let value): backgroundTasks = value
        case .notice(let notice): complete(UUID().uuidString, content: .notice(notice))
        case .todos(let steps): complete("todos-" + (currentTurnID?.uuidString ?? "idle"), content: .todos(steps))
        case .sessionReady(let id):
            if thread?.provider != .appleIntelligence {
                app?.updateThread(threadID) { $0.providerSessionID = id }
            }
        case .turnStarted(let id):
            phase = .running
            if let index = turns.firstIndex(where: { $0.id == currentTurnID }) { turns[index].providerTurnID = id }
        case .assistantMessageID(let id):
            if let index = turns.firstIndex(where: { $0.id == currentTurnID }) { turns[index].providerAnchor = id }
        case .turnCompleted(let status, let error):
            if let error { complete(UUID().uuidString, content: .notice(Notice(level: .error, message: error))) }
            finishTurn(status)
        case .exited:
            if sessionStart == nil {
                session = nil
                if isRunning { finishTurn(.failed) }
            }
        case .modeChanged(let mode): app?.updateThread(threadID) { $0.interactionMode = mode }
        case .title(let title): app?.updateThread(threadID) { if !$0.hasCustomTitle { $0.title = title } }
        }
        scheduleSave()
    }
    private func finishTurn(_ status: TurnStatus) {
        flushDeltas()
        if let index = turns.firstIndex(where: { $0.id == currentTurnID }) {
            if status == .completed, !turns.contains(where: { $0.status == .completed }) {
                generateFirstTurnTitle(for: turns[index])
            }
            turns[index].status = status
            turns[index].completedAt = .now
        }
        for entry in entries {
            switch entry.item.content {
            case .assistant(var message):
                message.isStreaming = false
                entry.item.content = .assistant(message)
            case .reasoning(var reasoning):
                reasoning.isStreaming = false
                entry.item.content = .reasoning(reasoning)
            default: break
            }
        }
        if let id = currentTurnID {
            complete(
                "turn-end-" + id.uuidString,
                content: .turnEnd(
                    TurnSummary(
                        turnID: id, status: status, duration: turnStartedAt.map { Date.now.timeIntervalSince($0) } ?? 0)
                ))
        }
        currentTurnID = nil
        phase = .idle
        turnStartedAt = nil
        approvals = []
        questions = []
        previews = [:]
        app?.updateThread(threadID) {
            $0.lastStatus = status
            $0.updatedAt = .now
        }
        saveNow()
        if pendingSend != nil {
            sendPending()
        } else if status == .completed, !followUps.isEmpty {
            let next = takeBundle(startingAt: 0)
            autoStartedTurnToken &+= 1
            phase = .starting
            Task { await startTurn(next) }
        }
    }
    private func generateFirstTurnTitle(for turn: TurnRecord) {
        guard let app, let thread, !thread.hasCustomTitle, !thread.didAttemptTitleGeneration,
            let entry = entries.first(where: { $0.id == turn.userItemID }),
            case .user(let message) = entry.item.content
        else { return }
        app.updateThread(threadID) { $0.didAttemptTitleGeneration = true }
        isGeneratingTitle = true
        titleTask = Task { [weak self] in
            defer {
                self?.isGeneratingTitle = false
                self?.titleTask = nil
            }
            guard !Task.isCancelled else { return }
            let title = await app.generateThreadTitle(for: message.text, provider: thread.provider)
            guard let self else { return }
            if !Task.isCancelled, let title, self.thread?.hasCustomTitle == false {
                app.updateThread(threadID) { $0.title = title }
            }
        }
    }
    private func complete(_ id: String, content: TimelineItem.Content) {
        flushDeltas()
        if let entry = entries.first(where: { $0.id == id }) {
            switch (content, entry.item.content) {
            case (.assistant(let final), .assistant(var current)) where final.text.isEmpty:
                current.isStreaming = false
                entry.item.content = .assistant(current)
            case (.reasoning(let final), .reasoning(var current)) where final.text.isEmpty:
                current.isStreaming = false
                entry.item.content = .reasoning(current)
            case (.plan(let final), .plan(var current)) where final.markdown.isEmpty:
                current.state = final.state
                entry.item.content = .plan(current)
            default: entry.item.content = content
            }
        } else {
            entries.append(TimelineEntry(TimelineItem(id: id, turnID: currentTurnID, content: content)))
        }
    }
    private func queueDelta(_ id: String, _ kind: DeltaKind, _ text: String) {
        if !entries.contains(where: { $0.id == id }) {
            let content: TimelineItem.Content
            switch kind {
            case .message: content = .assistant(AssistantMessage(text: "", isStreaming: true))
            case .reasoning: content = .reasoning(ReasoningBlock(text: "", isStreaming: true))
            case .plan: content = .plan(ProposedPlan(markdown: "", state: .drafting))
            case .toolOutput: return
            }
            entries.append(TimelineEntry(TimelineItem(id: id, turnID: currentTurnID, content: content)))
        }
        pendingDeltas[id, default: (kind, "")].1 += text
        guard flushTask == nil else { return }
        flushTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(45))
            self?.flushDeltas()
        }
    }
    private func flushDeltas() {
        flushTask?.cancel()
        flushTask = nil
        for (id, delta) in pendingDeltas {
            guard let entry = entries.first(where: { $0.id == id }) else { continue }
            switch (delta.0, entry.item.content) {
            case (.message, .assistant(var value)):
                value.text += delta.1
                entry.item.content = .assistant(value)
            case (.reasoning, .reasoning(var value)):
                value.text += delta.1
                entry.item.content = .reasoning(value)
            case (.plan, .plan(var value)):
                value.markdown += delta.1
                entry.item.content = .plan(value)
            case (.toolOutput, .tool(var value)):
                value.appendOutput(delta.1)
                entry.item.content = .tool(value)
            default: break
            }
        }
        pendingDeltas = [:]
    }
    func scheduleSave() {
        guard !isClosed, persistenceEnabled, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard persistenceEnabled, !isLoadingHistory, app?.canPersistThread(threadID) != false else { return }
        let snapshot = snapshotForPersistence()
        guard let persistence else {
            DiskWriter.shared.encodeAndWrite(snapshot, to: Storage.threadURL(threadID))
            return
        }
        // Saves run one after another, so an older snapshot never lands after a newer one.
        let previous = documentSaveChain
        documentSaveChain = Task {
            await previous?.value
            await persistence.saveDocument(snapshot)
        }
    }
    /// Saves the thread now and resolves once every save has reached the host's store.
    public func flushPersistence() async {
        saveNow()
        await documentSaveChain?.value
        await app?.flushThreadPersistence()
    }
    func snapshotForPersistence() -> ThreadDocument {
        flushDeltas()
        var document = ThreadDocument(threadID: threadID)
        document.items = entries.map(\.item)
        document.turns = turns
        document.followUps = followUps
        document.usage = usage
        document.continuation = continuation
        return document
    }
    func unsavedSnapshot() -> ThreadDocument? { isLoadingHistory ? nil : snapshotForPersistence() }
    func cancelPersistence() {
        persistenceEnabled = false
        saveTask?.cancel()
        flushTask?.cancel()
    }
    var holdsOnlyPersistedState: Bool {
        !isRunning && session == nil && draft.isEmpty && followUps.isEmpty && approvals.isEmpty && questions.isEmpty
    }
    public func bundleFollowUp(_ id: UUID, onto target: UUID) {
        guard id != target,
            let targetIndex = followUps.firstIndex(where: { $0.id == target }),
            followUps.firstIndex(where: { $0.id == id }) != nil
        else { return }
        let bundle = followUps[targetIndex].bundleID ?? UUID()
        followUps[targetIndex].bundleID = bundle
        var dragged = followUps.remove(at: followUps.firstIndex(where: { $0.id == id })!)
        dragged.bundleID = bundle
        // The target still carries the bundle, so this always finds at least it.
        let insertAt = (followUps.lastIndex(where: { $0.bundleID == bundle }) ?? (followUps.count - 1)) + 1
        followUps.insert(dragged, at: min(insertAt, followUps.count))
        saveRevision += 1
        scheduleSave()
    }

    /// Takes a prompt out of its bundle on purpose (the link tapped, or the row dragged
    /// out): it goes as its own message again, and a bundle left with one prompt dissolves.
    public func unbundleFollowUp(_ id: UUID) {
        guard let index = followUps.firstIndex(where: { $0.id == id }), followUps[index].bundleID != nil else { return }
        followUps[index].bundleID = nil
        tidyBundles()
        saveRevision += 1
        scheduleSave()
    }

    /// Drops a prompt from its bundle when neither neighbour shares it, and dissolves
    /// a bundle left with a single prompt.
    private func unbundleIfSeparated(_ id: UUID) {
        guard let index = followUps.firstIndex(where: { $0.id == id }),
            let bundle = followUps[index].bundleID
        else { return }
        let prevShares = index > 0 && followUps[index - 1].bundleID == bundle
        let nextShares = index + 1 < followUps.count && followUps[index + 1].bundleID == bundle
        guard !prevShares && !nextShares else { return }
        followUps[index].bundleID = nil
        let remaining = followUps.filter { $0.bundleID == bundle }
        if remaining.count == 1, let lone = followUps.firstIndex(where: { $0.id == remaining[0].id }) {
            followUps[lone].bundleID = nil
        }
    }

    /// Clears any bundle held by only one prompt.
    private func tidyBundles() {
        var counts: [UUID: Int] = [:]
        for prompt in followUps {
            if let bundle = prompt.bundleID { counts[bundle, default: 0] += 1 }
        }
        for index in followUps.indices {
            if let bundle = followUps[index].bundleID, counts[bundle] == 1 {
                followUps[index].bundleID = nil
            }
        }
    }

    /// The merged prompt for the bundle starting at `index`, without removing it.
    private func mergedBundle(startingAt index: Int) -> FollowUpPrompt {
        let first = followUps[index]
        guard let bundle = first.bundleID else { return first }
        var end = index
        while end + 1 < followUps.count, followUps[end + 1].bundleID == bundle { end += 1 }
        let members = Array(followUps[index...end])
        var merged = first
        merged.text = Self.bundleText(members)
        merged.attachments = members.flatMap { $0.attachments }
        merged.bundleID = nil
        return merged
    }

    /// The text of a bundle going out as one message. With no attachment among the
    /// members, their texts one after the other; otherwise each message is numbered and
    /// names its own pictures (by their order among the images sent, which is the order
    /// the merged attachments keep) and files (by path) under it, so the model never has
    /// to guess which picture or file came with which of the messages.
    static func bundleText(_ members: [FollowUpPrompt]) -> String {
        let texts = members.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard members.count > 1, members.contains(where: { !$0.attachments.isEmpty }) else {
            return texts.filter { !$0.isEmpty }.joined(separator: "\n\n")
        }
        var imageNumber = 0
        var sections: [String] = []
        for (offset, member) in members.enumerated() {
            let number = offset + 1
            var lines = ["Message \(number):"]
            if !texts[offset].isEmpty { lines.append(texts[offset]) }
            let named = member.attachments.map { attachment -> String in
                guard attachment.isImage else { return "file \(attachment.path)" }
                imageNumber += 1
                return "image \(imageNumber) (\(attachment.name))"
            }
            if !named.isEmpty {
                lines.append("Attached to message \(number): " + named.joined(separator: ", ") + ".")
            }
            sections.append(lines.joined(separator: "\n"))
        }
        let header =
            "\(members.count) messages sent together. The pictures and files a message came with are named under it, the pictures numbered in the order they are attached."
        return ([header] + sections).joined(separator: "\n\n")
    }

    /// Removes the prompt at `index` and every following adjacent prompt with the same
    /// non-nil bundle, returning them as one merged prompt.
    private func takeBundle(startingAt index: Int) -> FollowUpPrompt {
        let merged = mergedBundle(startingAt: index)
        let bundle = followUps[index].bundleID
        if let bundle {
            var end = index
            while end + 1 < followUps.count, followUps[end + 1].bundleID == bundle { end += 1 }
            followUps.removeSubrange(index...end)
        } else {
            followUps.remove(at: index)
        }
        return merged
    }

    public func removeFollowUp(_ id: UUID) {
        followUps.removeAll { $0.id == id }
        tidyBundles()
        saveRevision += 1
        scheduleSave()
    }

    /// Moves a queued follow-up next to another one, for drag reordering. A no-op
    /// when it is already there, so hovering the same half never churns.
    /// Moves a follow-up to sit right before or after `target`; returns whether the queue changed.
    @discardableResult
    public func moveFollowUp(_ id: UUID, to target: UUID, placeAfter: Bool) -> Bool {
        guard id != target,
            let from = followUps.firstIndex(where: { $0.id == id }),
            let to = followUps.firstIndex(where: { $0.id == target })
        else { return false }
        var dest = to + (placeAfter ? 1 : 0)
        if from < dest { dest -= 1 }
        guard from != dest else { return false }
        let prompt = followUps.remove(at: from)
        followUps.insert(prompt, at: dest)
        unbundleIfSeparated(id)
        saveRevision += 1
        scheduleSave()
        return true
    }

    public func updateFollowUp(_ id: UUID, text: String, attachments: [Attachment]) {
        guard let index = followUps.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, attachments.isEmpty {
            followUps.remove(at: index)
            tidyBundles()
        } else {
            followUps[index].text = text
            followUps[index].attachments = attachments
        }
        saveRevision += 1
        scheduleSave()
    }

}
typealias ThreadRuntime = ChatRuntime
