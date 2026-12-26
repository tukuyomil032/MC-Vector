// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore
import Synchronization

/// The host's reaction to `create_server`: select the new server in the app and return its
/// control, so the conversation carries on with it.
public typealias AssistantServerCreatedHandler = @MainActor @Sendable (CreatedServerInfo) async -> (any ServerControl)?

/// The host's reaction to a tool that can change the files of the server with this id.
public typealias AssistantFilesChangedHandler = @MainActor @Sendable (String) -> Void

/// Why a session could not start.
public enum AssistantSessionError: Error, LocalizedError, Equatable {
    case toolServerFailed(String)
    case threadNotFound
    case storeFailed(String)

    public var errorDescription: String? { message(using: MCVectorAssistantLocalization.bundleLocalizer) }

    /// The message in the app's language: pass the app's localizer (`L10n.t`).
    public func message(using localizer: MCVectorAssistantLocalizer) -> String {
        switch self {
        case .toolServerFailed(let reason): localizer("native.assistant.error.toolServer", ["reason": reason])
        case .threadNotFound: localizer("native.assistant.error.threadNotFound", [:])
        case .storeFailed(let reason): localizer("native.assistant.error.storeFailed", ["reason": reason])
        }
    }
}

/// One open conversation: the model and runtime the chat view shows, the local MCP server that
/// serves the MC-Vector tools to the CLI, and the binding to the conversation's server.
@MainActor
public final class AssistantSession {
    public let model: AssistantModel
    public let runtime: ChatRuntime
    /// The server the conversation works on; nil until `create_server` makes one.
    public var serverID: String? { binding.current.serverID }

    /// Called after `create_server` succeeds. Select the new server and return its control.
    public var onServerCreated: AssistantServerCreatedHandler? {
        get { hooks.handler.withLock { $0 } }
        set { hooks.handler.withLock { $0 = newValue } }
    }

    /// Called with a server's id after a tool that can change its files has run.
    public var onFilesChanged: AssistantFilesChangedHandler? {
        get { hooks.filesChanged.withLock { $0 } }
        set { hooks.filesChanged.withLock { $0 = newValue } }
    }

    public var threadID: UUID { runtime.threadID }

    private let mcp: MCPServer
    private let binding: ServerBinding
    private let hooks: SessionHooks
    private var isEnded = false

    init(model: AssistantModel, runtime: ChatRuntime, mcp: MCPServer, binding: ServerBinding, hooks: SessionHooks) {
        self.model = model
        self.runtime = runtime
        self.mcp = mcp
        self.binding = binding
        self.hooks = hooks
    }

    #if DEBUG
        /// Capture tooling (debug builds): runs one of this conversation's MC-Vector tools the way
        /// the CLI would call it, e.g. `search_plugins` before an install card, as the model does.
        public func callToolForCapture(_ name: String, arguments: JSONValue) async throws -> MCPToolResult {
            try await mcp.callToolForCapture(named: name, arguments: MCPValue(arguments))
        }
    #endif

    /// Saves the conversation, stops the CLI and shuts the tool server down. Safe to call twice.
    public func end() async {
        guard !isEnded else { return }
        isEnded = true
        await runtime.close()
        await mcp.stop()
    }
}

/// What the tools reach back to, set once the session exists.
final class SessionHooks: Sendable {
    let handler = Mutex<AssistantServerCreatedHandler?>(nil)
    let filesChanged = Mutex<AssistantFilesChangedHandler?>(nil)

    func tellFilesChanged(_ serverID: String) async {
        let handler = filesChanged.withLock { $0 }
        await handler?(serverID)
    }
}

/// Starts conversations with the assistant: a model, a runtime and an MCP server that serves the
/// MC-Vector tools over loopback with a per-conversation bearer token.
@MainActor
public final class AssistantSessionFactory {
    /// The tool server's name; tool ids look like `mcp__mcvector__start_server`.
    public static let mcpServerName = "mcvector"

    public let settings: AssistantSettings
    public let store: ConversationStore
    private let backend: any AssistantBackend
    private let localizer: MCVectorAssistantLocalizer

    public convenience init(
        settings: AssistantSettings,
        store: ConversationStore = ConversationStore(rootDirectory: ConversationStore.defaultRootDirectory),
        localizer: @escaping MCVectorAssistantLocalizer = MCVectorAssistantLocalization.bundleLocalizer
    ) {
        self.init(settings: settings, store: store, backend: CoreBackend(), localizer: localizer)
    }

    init(
        settings: AssistantSettings,
        store: ConversationStore,
        backend: any AssistantBackend,
        localizer: @escaping MCVectorAssistantLocalizer
    ) {
        self.settings = settings
        self.store = store
        self.backend = backend
        self.localizer = localizer
    }

    /// Starts a conversation for `serverID` (nil: no server yet, only `create_server` is offered
    /// at first). Pass `threadID` to restore a saved conversation of that server.
    ///
    /// `serverName` only appears in the instructions the model gets. `control` is the app's
    /// handle on the server's process (start, stop, logs, online players).
    public func startSession(
        serverID: String?,
        serverName: String? = nil,
        control: (any ServerControl)?,
        threadID: UUID? = nil,
        newThreadID: UUID? = nil,
        onHistoryChange: (@MainActor @Sendable (String?) async -> Void)? = nil
    ) async throws -> AssistantSession {
        // The conversation's own folder is the CLI's working directory: nothing inside servers/<id>.
        let workingDirectory: URL
        let restored: ChatThread?
        do {
            workingDirectory = try await store.workingDirectory(serverID: serverID)
            if let threadID {
                guard let thread = try await store.loadThread(serverID: serverID, threadID: threadID) else {
                    throw AssistantSessionError.threadNotFound
                }
                restored = thread
            } else {
                restored = nil
            }
        } catch let error as AssistantSessionError {
            throw error
        } catch {
            throw AssistantSessionError.storeFailed(error.localizedDescription)
        }

        // A new conversation is only written once something changes; until then it is just bound
        // to its folder, so saves always land in the right place.
        let provider = settings.defaultProvider
        var thread =
            restored
            ?? ChatThread(
                provider: provider, model: settings.lastModel(for: provider),
                effort: settings.lastEffort(for: provider), runtimeMode: .supervised
            )
        if restored == nil, let newThreadID { thread.id = newThreadID }
        do { try await store.bind(threadID: thread.id, serverID: serverID) } catch {
            throw AssistantSessionError.storeFailed(error.localizedDescription)
        }

        let binding = ServerBinding(serverID: serverID, control: control)
        let plugins = PluginRecordCache()
        let choices = ApprovalChoiceStore()
        let hooks = SessionHooks()
        let mcp = MCPServer(name: Self.mcpServerName, version: "1.0.0")
        let creationThreadID = thread.id
        let backend = self.backend
        let store = self.store
        let toolContext = MCVectorToolContext(
            binding: binding, backend: backend, plugins: plugins, choices: choices, localizer: localizer,
            onFilesChanged: { [hooks] in await hooks.tellFilesChanged($0) },
            onServerCreated: { [hooks] created in
                let handler = hooks.handler.withLock { $0 }
                let newControl = await handler?(created)
                binding.bind(serverID: created.server.id, control: newControl)
                // The conversation now belongs to the new server; later saves go there.
                _ = try? await store.move(threadID: creationThreadID, toServerID: created.server.id)
                await onHistoryChange?(serverID)
                await onHistoryChange?(created.server.id)
            })
        let policy: AssistantToolPolicy?
        let onDeviceTools = thread.provider == .appleIntelligence ? Self.onDeviceTools(context: toolContext) : nil
        if thread.provider == .appleIntelligence {
            policy = nil
        } else {
            await MCVectorTools.register(on: mcp, context: toolContext)
            let url: URL
            let token: String
            do {
                url = try await mcp.start()
                guard let started = await mcp.bearerToken else {
                    throw AssistantSessionError.toolServerFailed("no access token")
                }
                token = started
            } catch {
                await mcp.stop()
                throw AssistantSessionError.toolServerFailed(error.localizedDescription)
            }
            policy = AssistantToolPolicy(
                mcpServers: [
                    .http(
                        name: Self.mcpServerName, url: url.absoluteString, headers: ["Authorization": "Bearer \(token)"]
                    )
                ],
                disableBuiltInTools: true,
                instructions: Self.instructions(serverName: serverName, hasServer: serverID != nil),
                permissions: settings.toolPermissions
            )
        }
        let persistence = StoreThreadPersistence(store: store, binding: binding, onHistoryChange: onHistoryChange)
        let model = AssistantModel(
            settings: settings,
            workingDirectory: workingDirectory,
            toolPolicy: policy,
            persistenceEnabled: true,
            previewProvider: MCVectorPreviewProvider(
                binding: binding, backend: backend, plugins: plugins, localizer: localizer),
            approvalChoiceStore: choices,
            threads: [thread],
            threadPersistence: persistence,
            unsavedThreadIDs: restored == nil ? [thread.id] : [],
            resumeRecovery: SessionResumeRecovery(
                rebuild: { ContextRebuilder.prompt(from: $0) },
                notice: localizer("native.assistant.history.continued", [:])),
            onDeviceTools: onDeviceTools,
            onDeviceServerName: serverName,
            onDeviceLocalizer: localizer
        )
        model.selectedThreadID = thread.id
        return AssistantSession(
            model: model, runtime: model.runtime(for: thread.id), mcp: mcp, binding: binding, hooks: hooks
        )
    }

    /// The tools Apple Intelligence calls in the app, where the system has the model.
    static func onDeviceTools(context: MCVectorToolContext) -> (any Sendable)? {
        #if canImport(FoundationModels)
            if #available(macOS 26, *) { return MCVectorOnDeviceTools(context: context) }
        #endif
        return nil
    }

    /// The system instructions for the conversation: the tools are the only way to reach the server.
    static func instructions(serverName: String?, hasServer: Bool) -> String {
        var text = "You are MC-Vector's Minecraft server assistant. "
        if hasServer {
            text += "You help with the server" + (serverName.map { " \"\($0)\"" } ?? "") + ". "
        } else {
            text += "No server is selected yet. Help the user create one with create_server, then set it up. "
        }
        text += "The server can only be read or changed through the mcvector tools. "
        text +=
            "Every change goes through the user's approval, so explain what you are about to change before you call a tool that writes. "
        text += "Read a file before you rewrite it. Reply in the language the user writes in."
        return text
    }
}

/// Saves a conversation through the `ConversationStore`; the store tracks where it belongs.
struct StoreThreadPersistence: ThreadPersistence {
    let store: ConversationStore

    let binding: ServerBinding
    let onHistoryChange: (@MainActor @Sendable (String?) async -> Void)?

    func loadDocument(threadID: UUID) async -> ThreadDocument? {
        // The location is already bound when the conversation was started or restored.
        try? await store.loadBound(threadID: threadID)
    }

    func saveDocument(_ document: ThreadDocument) async {
        if (try? await store.save(document)) != nil { await onHistoryChange?(binding.current.serverID) }
    }

    func saveThread(_ thread: ChatThread) async {
        if (try? await store.saveThread(thread)) != nil { await onHistoryChange?(binding.current.serverID) }
    }
}
