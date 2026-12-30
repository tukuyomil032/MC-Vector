// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retain thread preferences and management; remove projects, Hydra, and coding services; export the host and UI-facing model API; accept restored threads, a host thread store, and shared approval choices. Not the original Droppy Code.
import Foundation
import Observation

struct AppAlert: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}
@Observable @MainActor
public final class AssistantModel {
    public let settings: AssistantSettings
    public let providers: ProviderRegistry
    public private(set) var threads: [ChatThread]
    public var selectedThreadID: UUID?
    var alert: AppAlert?
    @ObservationIgnored public var onDeviceTools: (any Sendable)?
    @ObservationIgnored public var onDeviceServerName: String?
    @ObservationIgnored public var onDeviceLocalizer: OnDeviceLocalizer?
    public var toolPolicy: AssistantToolPolicy?
    public var workingDirectory: URL
    @ObservationIgnored public let approvalChoiceStore: ApprovalChoiceStore
    @ObservationIgnored private var runtimes: [UUID: ChatRuntime] = [:]
    @ObservationIgnored let persistenceEnabled: Bool
    public var previewProvider: (any ApprovalPreviewProvider)?
    @ObservationIgnored let threadPersistence: (any ThreadPersistence)?
    let resumeRecovery: SessionResumeRecovery?
    @ObservationIgnored var providerSessionFactory: (@MainActor (SessionConfiguration) -> any ProviderSession)?
    @ObservationIgnored private var threadSaveChain: Task<Void, Never>?
    @ObservationIgnored private var unsavedThreadIDs: Set<UUID>
    @ObservationIgnored var titleGenerator: (@MainActor (String, ProviderKind) async -> String?)?
    /// `threads` seeds the model (a restored conversation); `threadPersistence` replaces the
    /// default file storage for thread histories and thread settings.
    /// Pass the IDs of draft threads in `unsavedThreadIDs` to persist them only after a send.
    public init(
        settings: AssistantSettings = AssistantSettings(),
        workingDirectory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath),
        toolPolicy: AssistantToolPolicy? = nil,
        persistenceEnabled: Bool = true,
        previewProvider: (any ApprovalPreviewProvider)? = nil,
        approvalChoiceStore: ApprovalChoiceStore = ApprovalChoiceStore(),
        threads: [ChatThread]? = nil,
        threadPersistence: (any ThreadPersistence)? = nil,
        unsavedThreadIDs: Set<UUID> = [],
        resumeRecovery: SessionResumeRecovery? = nil,
        onDeviceTools: (any Sendable)? = nil,
        onDeviceServerName: String? = nil,
        onDeviceLocalizer: OnDeviceLocalizer? = nil
    ) {
        self.settings = settings
        self.providers = ProviderRegistry(settings: settings)
        self.workingDirectory = workingDirectory
        self.toolPolicy = toolPolicy
        self.onDeviceTools = onDeviceTools
        self.onDeviceServerName = onDeviceServerName
        self.onDeviceLocalizer = onDeviceLocalizer
        self.persistenceEnabled = persistenceEnabled
        self.previewProvider = previewProvider
        self.approvalChoiceStore = approvalChoiceStore
        self.threadPersistence = threadPersistence
        self.resumeRecovery = resumeRecovery
        self.unsavedThreadIDs = unsavedThreadIDs
        self.threads = threads ?? (persistenceEnabled && threadPersistence == nil ? Storage.loadLibrary().threads : [])
    }
    public func thread(_ id: UUID) -> ChatThread? { threads.first { $0.id == id } }
    public func updateThread(_ id: UUID, _ change: (inout ChatThread) -> Void) {
        guard let index = threads.firstIndex(where: { $0.id == id }) else { return }
        change(&threads[index])
        scheduleSave()
    }
    public func existingRuntime(for id: UUID) -> ChatRuntime? { runtimes[id] }
    public func runtime(for id: UUID) -> ChatRuntime {
        if let runtime = runtimes[id] { return runtime }
        let runtime = ChatRuntime(
            threadID: id, app: self, persistenceEnabled: persistenceEnabled, persistence: threadPersistence)
        runtimes[id] = runtime
        return runtime
    }
    @discardableResult public func newThread(provider: ProviderKind? = nil) -> ChatThread? {
        let provider = provider ?? settings.defaultProvider
        let thread = ChatThread(
            provider: provider, model: settings.lastModel(for: provider), effort: settings.lastEffort(for: provider),
            runtimeMode: .supervised)
        threads.append(thread)
        selectedThreadID = thread.id
        scheduleSave()
        return thread
    }
    public func rename(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        updateThread(id) {
            $0.title = title
            $0.hasCustomTitle = true
        }
    }
    package func sessionConfiguration(for thread: ChatThread) async -> SessionConfiguration {
        let executable =
            providerSessionFactory == nil
            ? await providers.resolvedExecutable(for: thread.provider)?.url : nil
        let onDevice = thread.provider == .appleIntelligence
        return SessionConfiguration(
            provider: thread.provider, executable: executable, workingDirectory: workingDirectory,
            environment: providers.environment(for: thread.provider),
            resumeID: onDevice ? nil : thread.providerSessionID,
            resumeAt: onDevice ? nil : thread.providerResumeAt, model: thread.model, effort: thread.effort,
            fastMode: thread.fastMode,
            runtimeMode: thread.runtimeMode, interactionMode: thread.interactionMode, toolPolicy: toolPolicy,
            onDeviceTools: onDeviceTools, onDeviceServerName: onDeviceServerName,
            onDeviceLocalizer: onDeviceLocalizer,
            onDevicePolicy: { [weak self] in
                var policy = self?.toolPolicy ?? AssistantToolPolicy()
                policy.permissions.merge(self?.settings.toolPermissions ?? [:]) { _, setting in setting }
                return policy
            })
    }
    func textEngine(preferring provider: ProviderKind?) -> TextGeneration.Engine? {
        let preferred = provider ?? settings.defaultProvider
        if preferred == .appleIntelligence { return .appleIntelligence }
        for kind in [preferred] + providers.availableProviders {
            guard let executable = providers.executable(for: kind) else { continue }
            let environment = providers.environment(for: kind)
            switch kind {
            case .claude: return .claude(executable: executable, environment: environment)
            case .codex:
                return .codex(
                    executable: executable, environment: environment,
                    model: settings.lastModel(for: kind) ?? "default")
            case .appleIntelligence: continue
            }
        }
        return nil
    }
    func generateThreadTitle(for message: String, provider: ProviderKind) async -> String? {
        if provider != .appleIntelligence, let titleGenerator { return await titleGenerator(message, provider) }
        guard let engine = textEngine(preferring: provider) else { return nil }
        return await TextGeneration.threadTitle(for: message, engine: engine)
    }
    func scheduleSave() {
        guard persistenceEnabled else { return }
        if let threadPersistence {
            // Saves run one after another, so an older snapshot never lands after a newer one.
            let snapshot = threads.filter { !unsavedThreadIDs.contains($0.id) }
            let previous = threadSaveChain
            threadSaveChain = Task {
                await previous?.value
                for thread in snapshot { await threadPersistence.saveThread(thread) }
            }
            return
        }
        var library = Library()
        library.threads = threads.filter { !unsavedThreadIDs.contains($0.id) }
        DiskWriter.shared.encodeAndWrite(library, to: Storage.libraryURL)
    }
    func canPersistThread(_ id: UUID) -> Bool { !unsavedThreadIDs.contains(id) }

    @discardableResult
    func markThreadSent(_ id: UUID) -> Bool { unsavedThreadIDs.remove(id) != nil }

    /// Wait for the currently queued thread settings to reach the host's store.
    public func flushThreadPersistence() async {
        await threadSaveChain?.value
    }
    func threadNeedsAttention(_ id: UUID) { updateThread(id) { $0.hasUnread = selectedThreadID != id } }
    func turnFinished(_ id: UUID, status: TurnStatus, continues: Bool) {
        updateThread(id) {
            $0.lastStatus = status
            $0.updatedAt = .now
        }
    }
}
typealias AppModel = AssistantModel
