// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import AIAssistantUI
import Foundation
import MCVectorAssistant
import MCVectorCore
import Observation

/// Owns thread selection, history, and live assistant sessions across the panel and window.
@MainActor @Observable
final class AssistantSessions {
    /// A server's conversation, or why there is none yet.
    enum State {
        case starting
        case ready(AssistantSession)
        case failed(String)
    }

    /// The key for the conversation that is not bound to a server.
    nonisolated static let unboundKey = "unbound"

    typealias HistoryChanged = @MainActor @Sendable (String?) async -> Void
    typealias SessionStarter =
        @MainActor (
            _ serverID: String?, _ serverName: String?, _ control: (any ServerControl)?,
            _ savedID: UUID?, _ newID: UUID, _ onHistoryChange: @escaping HistoryChanged
        ) async throws -> AssistantSession

    private struct LiveThread {
        var serverID: String?
        var state: State
        let restoring: Bool
        var lastSelected: Date = .now
    }

    private var live: [UUID: LiveThread] = [:]
    private var selected: [String: UUID] = [:]
    private var history: [String: [AssistantThreadSummary]] = [:]
    @ObservationIgnored private var startups: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var retiring: [UUID: (serverID: String?, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var deleting: Set<UUID> = []
    @ObservationIgnored private var historyUpdates: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var isEnding = false
    private let startSession: SessionStarter
    let factory: AssistantSessionFactory
    private let runtime: ServerRuntime
    private let app: AppState
    private let localizer: MCVectorAssistantLocalizer

    init(
        app: AppState, runtime: ServerRuntime, settings: AssistantSettings,
        store: ConversationStore = ConversationStore(rootDirectory: ConversationStore.defaultRootDirectory),
        startSession: SessionStarter? = nil
    ) {
        self.app = app
        self.runtime = runtime
        let localizer: MCVectorAssistantLocalizer = { key, arguments in L10n.t(key, arguments) }
        self.localizer = localizer
        let factory = AssistantSessionFactory(settings: settings, store: store, localizer: localizer)
        self.factory = factory
        self.startSession =
            startSession ?? { serverID, name, control, savedID, newID, onHistoryChange in
                try await factory.startSession(
                    serverID: serverID, serverName: name, control: control, threadID: savedID,
                    newThreadID: newID, onHistoryChange: onHistoryChange)
            }
        // The chat UI's strings come from the app's catalog (Japanese and English).
        AssistantStrings.lookup = { key, arguments in
            let text = L10n.t(key, arguments)
            return text == key ? nil : text
        }
        AssistantStrings.locale = { Locale(identifier: L10n.language) }
    }

    nonisolated static func key(for serverID: String?) -> String { serverID ?? unboundKey }

    func selectedThreadID(for serverID: String?) -> UUID? { selected[Self.key(for: serverID)] }

    func state(for serverID: String?) -> State? {
        selectedThreadID(for: serverID).flatMap { live[$0]?.state }
    }

    func threads(for serverID: String?) -> [AssistantThreadSummary] {
        withActivity(history[Self.key(for: serverID)] ?? [], serverID: serverID)
    }

    func refreshThreads(for serverID: String?) async {
        await updateHistory(for: serverID)
    }

    /// Serialize cache updates for a server so an older disk read can't overwrite a later save.
    private func updateHistory(for serverID: String?, threadID: UUID? = nil) async {
        guard !isEnding else { return }
        let key = Self.key(for: serverID)
        let previous = historyUpdates[key]
        let update = Task {
            await previous?.value
            guard !isEnding else { return }
            do {
                if let threadID, var summaries = history[key] {
                    let summary = try await factory.store.threadSummary(serverID: serverID, threadID: threadID)
                    summaries.removeAll { $0.id == threadID }
                    if let summary { summaries.append(summary) }
                    history[key] = summaries.sorted { first, second in
                        if first.updatedAt != second.updatedAt { return first.updatedAt > second.updatedAt }
                        return first.id.uuidString < second.id.uuidString
                    }
                } else {
                    history[key] = try await factory.store.threadSummaries(serverID: serverID)
                }
            } catch {
                // Keep the last readable snapshot if the store is temporarily unavailable.
            }
        }
        historyUpdates[key] = update
        await update.value
    }

    func search(_ query: String, serverID: String?) async -> [AssistantThreadSummary] {
        let matches = (try? await factory.store.threadSummaries(serverID: serverID, query: query)) ?? []
        return withActivity(matches, serverID: serverID)
    }

    func ensureSession(for serverID: String?) {
        guard selectedThreadID(for: serverID) == nil else { return }
        newConversation(for: serverID)
        Task { await refreshThreads(for: serverID) }
    }

    func newConversation(for serverID: String?) {
        select(UUID(), serverID: serverID, restoring: false)
    }

    func open(threadID: UUID, for serverID: String?) {
        select(threadID, serverID: serverID, restoring: true)
    }

    func retry(for serverID: String?) {
        guard let id = selectedThreadID(for: serverID), let entry = live[id], case .failed = entry.state else { return }
        live[id] = nil
        select(id, serverID: serverID, restoring: entry.restoring)
    }

    private func select(_ id: UUID, serverID: String?, restoring: Bool) {
        guard !isEnding, !deleting.contains(id) else { return }
        if let existing = live[id], existing.serverID != serverID { return }
        if let existing = retiring[id], existing.serverID != serverID { return }
        selected[Self.key(for: serverID)] = id
        if live[id] == nil {
            live[id] = LiveThread(serverID: serverID, state: .starting, restoring: restoring)
            let serverName = serverID.flatMap { id in app.servers.first { $0.id == id }?.name }
            let control = serverID.map { RuntimeServerControl(runtime: runtime, serverID: $0) }
            let previous = retiring[id]?.task
            startups[id] = Task {
                defer { startups[id] = nil }
                await previous?.value
                guard !isEnding, !deleting.contains(id) else { return }
                do {
                    let session = try await startSession(serverID, serverName, control, restoring ? id : nil, id) {
                        [weak self] changedServerID in
                        await self?.updateHistory(for: changedServerID, threadID: id)
                    }
                    guard !isEnding, !deleting.contains(id) else {
                        await session.end()
                        return
                    }
                    session.onServerCreated = { [weak self, weak session] info in
                        guard let session else { return nil }
                        return await self?.serverCreated(info, session: session)
                    }
                    session.onFilesChanged = { [weak self] in self?.app.filesChanged($0) }
                    live[id]?.state = .ready(session)
                    observeActivity(of: session)
                    trimSessions(for: serverID)
                } catch {
                    let message =
                        (error as? AssistantSessionError)?.message(using: localizer)
                        ?? error.localizedDescription
                    live[id]?.state = .failed(message)
                }
            }
        } else {
            live[id]?.lastSelected = .now
        }
        trimSessions(for: serverID)
    }

    func rename(threadID: UUID, to title: String, serverID: String?) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        await startups[threadID]?.value
        await retiring[threadID]?.task.value
        guard canEdit(threadID, serverID: serverID) else { return }
        if case .ready(let session) = live[threadID]?.state {
            session.model.rename(threadID, to: title)
            await session.model.flushThreadPersistence()
        } else {
            _ = try? await factory.store.rename(threadID: threadID, to: title, serverID: serverID)
        }
        await updateHistory(for: serverID, threadID: threadID)
    }

    func setPinned(_ pinned: Bool, threadID: UUID, serverID: String?) async {
        await startups[threadID]?.value
        await retiring[threadID]?.task.value
        guard canEdit(threadID, serverID: serverID) else { return }
        if case .ready(let session) = live[threadID]?.state {
            session.model.updateThread(threadID) { $0.isPinned = pinned }
            await session.model.flushThreadPersistence()
        } else {
            _ = try? await factory.store.setPinned(pinned, threadID: threadID, serverID: serverID)
        }
        await updateHistory(for: serverID, threadID: threadID)
    }

    private func canEdit(_ id: UUID, serverID: String?) -> Bool {
        guard !isEnding, !deleting.contains(id) else { return false }
        if let entry = live[id] { return entry.serverID == serverID }
        if let entry = retiring[id] { return entry.serverID == serverID }
        return true
    }

    func delete(threadID: UUID, serverID: String?) async {
        guard canEdit(threadID, serverID: serverID) else { return }
        let wasLive: Bool
        if case .ready = live[threadID]?.state {
            wasLive = true
        } else {
            wasLive = retiring[threadID] != nil
        }
        deleting.insert(threadID)
        defer { deleting.remove(threadID) }
        endLiveThread(threadID)
        if selectedThreadID(for: serverID) == threadID { newConversation(for: serverID) }
        await startups[threadID]?.value
        await retiring[threadID]?.task.value
        if wasLive {
            if let result = try? await factory.store.deleteBound(threadID: threadID, fallbackServerID: serverID),
                result.serverID != serverID
            {
                await updateHistory(for: result.serverID, threadID: threadID)
            }
        } else {
            _ = try? await factory.store.delete(serverID: serverID, threadID: threadID)
        }
        await updateHistory(for: serverID, threadID: threadID)
    }

    private func withActivity(_ summaries: [AssistantThreadSummary], serverID: String?) -> [AssistantThreadSummary] {
        summaries.map { summary in
            var summary = summary
            if let entry = live[summary.id], entry.serverID == serverID, case .ready(let session) = entry.state {
                summary.activity = activity(of: session)
            }
            return summary
        }
    }

    private func activity(of session: AssistantSession) -> AssistantThreadActivity {
        if !session.runtime.approvals.isEmpty || !session.runtime.questions.isEmpty { return .awaitingApproval }
        return session.runtime.isRunning ? .working : .idle
    }

    private func observeActivity(of session: AssistantSession) {
        withObservationTracking {
            _ = activity(of: session)
            _ = session.runtime.isGeneratingTitle
        } onChange: { [weak self, weak session] in
            Task { @MainActor in
                guard let self, let session, case .ready(let current) = self.live[session.threadID]?.state,
                    current === session
                else { return }
                self.observeActivity(of: session)
                self.trimSessions(for: session.serverID)
            }
        }
    }

    private func trimSessions(for serverID: String?) {
        guard !isEnding else { return }
        let sameServer = live.filter { $0.value.serverID == serverID }
        let excess = sameServer.count - 4
        guard excess > 0 else { return }
        let selectedID = selectedThreadID(for: serverID)
        let candidates = sameServer.filter { id, entry in
            guard id != selectedID else { return false }
            switch entry.state {
            case .starting: return false
            case .failed: return true
            case .ready(let session):
                return activity(of: session) == .idle && !session.runtime.isGeneratingTitle
                    && session.runtime.draftIsEmpty
            }
        }.sorted { $0.value.lastSelected < $1.value.lastSelected }
        for (id, _) in candidates.prefix(excess) { endLiveThread(id) }
    }

    private func endLiveThread(_ id: UUID) {
        guard let entry = live.removeValue(forKey: id), case .ready(let session) = entry.state else { return }
        retiring[id] = (
            entry.serverID,
            Task {
                await session.end()
                retiring[id] = nil
            }
        )
    }

    private func serverCreated(_ info: CreatedServerInfo, session: AssistantSession) async -> (any ServerControl)? {
        await app.reloadServers()
        let id = info.server.id
        let threadID = session.threadID
        if case .ready(let current) = live[threadID]?.state, current === session {
            live[threadID]?.serverID = id
            if selected[Self.unboundKey] == threadID {
                selected[Self.unboundKey] = nil
                selected[id] = threadID
                app.selectServer(id)
            }
        }
        return RuntimeServerControl(runtime: runtime, serverID: id)
    }

    /// Ends every conversation and waits for in-flight startup to release its resources.
    func endAll() async {
        isEnding = true
        for id in Array(live.keys) { endLiveThread(id) }
        for startup in Array(startups.values) { await startup.value }
        for entry in Array(retiring.values) { await entry.task.value }
        selected = [:]
        for update in Array(historyUpdates.values) { await update.value }
        history = [:]
        historyUpdates = [:]
        isEnding = false
    }
}
