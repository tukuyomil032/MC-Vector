// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Removed delegation, coding diffs, global MCP management and usage ledger. Not the original Droppy Code.
import Foundation

enum CodexMCPDiscoveryError: Error, Equatable {
    case launchFailed
    case timedOut
    case exitCode(Int32)
    case nodeMissing
    case invalidJSON
}

typealias CodexMCPCommandRunner = @Sendable (URL, [String], [String: String]) throws -> ProcessOutput

private enum CodexMCPDiscovery {
    static func run(executable: URL, arguments: [String], environment: [String: String]) throws -> ProcessOutput {
        try ProcessOutputRunner(
            executableURL: executable,
            arguments: arguments,
            environment: environment,
            timeout: 5
        ).runChecked()
    }

    static func userServers(
        executable: URL,
        environment: [String: String],
        runner: CodexMCPCommandRunner
    ) throws -> [String] {
        let output = try run(
            executable, arguments: ["mcp", "list", "--json"], environment: environment, runner: runner)
        if output.status != 0 {
            if isMissingNode(output.stderr) { throw CodexMCPDiscoveryError.nodeMissing }
            throw CodexMCPDiscoveryError.exitCode(output.status)
        }
        guard let listed = JSONValue.parse(String(decoding: output.stdout, as: UTF8.self))?.array else {
            throw CodexMCPDiscoveryError.invalidJSON
        }

        // `codex mcp list --json` includes servers bundled by installed plugins. A dotted
        // `enabled=false` override is invalid for those entries, so keep only server names Codex
        // accepts as ordinary config entries. That preserves the existing plugin isolation.
        return try listed.compactMap { $0["name"]?.string }.filter { name in
            let overrideOutput = try run(
                executable,
                arguments: ["mcp", "list", "--json", "-c", CodexSession.disableOverride(for: name)],
                environment: environment,
                runner: runner
            )
            if overrideOutput.status != 0, isMissingNode(overrideOutput.stderr) {
                throw CodexMCPDiscoveryError.nodeMissing
            }
            return overrideOutput.status == 0
        }
    }

    private static func run(
        _ executable: URL,
        arguments: [String],
        environment: [String: String],
        runner: CodexMCPCommandRunner
    ) throws -> ProcessOutput {
        do {
            return try runner(executable, arguments, environment)
        } catch ProcessOutputError.launchFailed {
            throw CodexMCPDiscoveryError.launchFailed
        } catch ProcessOutputError.timedOut {
            throw CodexMCPDiscoveryError.timedOut
        } catch {
            // Do not forward subprocess errors; they can contain paths or environment details.
            throw CodexMCPDiscoveryError.launchFailed
        }
    }

    private static func isMissingNode(_ stderr: Data) -> Bool {
        String(decoding: stderr, as: UTF8.self).lowercased().contains("node: not found")
    }
}

@MainActor
final class CodexSession: ProviderSession {
    var onEvent: ((ProviderEvent) -> Void)?
    private let configuration: SessionConfiguration
    private var connection: JSONRPCConnection?
    private var threadID: String?
    private var turnID: String?
    private var activeModel: String?
    private var isStopping = false
    private var pendingRequests: [String: PendingRequest] = [:]
    /// The user's own MCP servers switched off for this session (launch `-c` and thread config).
    private(set) var disabledUserServers: [String] = []
    private enum PendingRequest {
        case decision(RPCID, payloads: [String: JSONValue])
        case permissions(RPCID, requested: JSONValue)
        case question(RPCID)
        /// An MCP tool approval Codex sends as an elicitation (codex_approval_kind "mcp_tool_call").
        case toolElicitation(RPCID)
    }
    private struct PolicySettings {
        var approvalPolicy: JSONValue
        var sandbox: JSONValue
        var sandboxPolicy: JSONValue
        var reviewer: JSONValue
    }
    init(configuration: SessionConfiguration) { self.configuration = configuration }
    var isRunning: Bool { connection.map { !$0.isClosed } ?? false }
    private var workingDirectory: String { configuration.workingDirectory.path }
    func start() async throws -> String {
        guard let executable = configuration.executable else {
            throw ProviderError.notInstalled(configuration.provider)
        }
        let launchEnvironment = MCPProviderConfig.codexLaunchEnvironment(
            configuration.environment, policy: configuration.toolPolicy)
        // MCP servers are started when app-server loads its config, not per thread, so the
        // policy goes in as launch-time `-c` overrides (the thread's `config` alone left the
        // mcvector tools missing).
        var overrides = configuration.toolPolicy.map { MCPProviderConfig.codexLaunchOverrides($0) } ?? []
        // Codex has no --strict-mcp-config: the user's own MCP servers (node_repl can run
        // JavaScript and write files) would sit next to MC-Vector's and bypass the approval
        // cards. Turn every one of them off for this session; personal settings stay as they are.
        if let policy = configuration.toolPolicy, policy.disableBuiltInTools {
            let ours = Set(policy.mcpServers.map(\.id))
            let theirs: [String]
            do {
                theirs = try await Self.userMCPServers(executable: executable, environment: launchEnvironment)
            } catch let error as CodexMCPDiscoveryError {
                throw ProviderError.failed(
                    Self.localizedMCPDiscoveryError(error, localizer: configuration.onDeviceLocalizer))
            }
            disabledUserServers = theirs.filter { !ours.contains($0) }
            for name in disabledUserServers {
                overrides += ["-c", Self.disableOverride(for: name)]
            }
        }
        let connection = try await Self.connect(
            executable: executable,
            arguments: ["app-server"] + overrides,
            directory: configuration.workingDirectory,
            environment: launchEnvironment
        ) { [weak self] connection in
            connection.onNotification = { self?.handleNotification($0, $1) }
            connection.onRequest = { self?.handleRequest($0, $1, $2) }
            connection.onClose = { self?.handleClose($0) }
        }
        self.connection = connection
        var started = false
        defer {
            if !started {
                connection.close()
                self.connection = nil
            }
        }
        let params = threadParameters

        if let resumeID = configuration.resumeID {
            var resume = params
            resume["threadId"] = .string(resumeID)
            resume["excludeTurns"] = true
            let result: JSONValue
            do {
                result = try await connection.request("thread/resume", .object(resume))
            } catch let error as RPCError where Self.isMissingThread(error, id: resumeID) {
                throw ProviderError.resumeSessionMissing
            }
            guard let id = result["thread"]?["id"]?.string, id == resumeID else {
                throw ProviderError.failed("Codex could not resume the original conversation.")
            }
            threadID = id
            activeModel = result["model"]?.string
            started = true
            return id
        }
        let result = try await connection.request("thread/start", .object(params))
        guard let id = result["thread"]?["id"]?.string else {
            throw ProviderError.failed("Codex did not start a thread.")
        }
        threadID = id
        activeModel = result["model"]?.string
        started = true
        return id
    }
    static func isMissingThread(_ error: RPCError, id: String) -> Bool {
        error.code == -32600
            && error.message.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(
                "no rollout found for thread id \(id)"
            ) == .orderedSame
    }

    func send(_ input: TurnInput) async throws {
        guard let connection, !connection.isClosed, let threadID else { throw ProviderError.notRunning }
        var content: [JSONValue] = []
        if let context = input.contextPrefix {
            content.append(["type": "text", "text": .string(context)])
        }
        content.append(["type": "text", "text": .string(input.text)])
        for image in input.images where image.isImage {
            content.append(["type": "localImage", "path": .string(image.path)])
        }
        let policy = policySettings(input.runtimeMode)
        var params: [String: JSONValue] = [
            "threadId": .string(threadID),
            "input": .array(content),
            "approvalPolicy": policy.approvalPolicy,
            "approvalsReviewer": policy.reviewer,
            "sandboxPolicy": policy.sandboxPolicy,
            "summary": "auto",
        ]
        let effort = input.effort.flatMap { $0.isEmpty ? nil : $0 }
        if let effort { params["effort"] = .string(effort) }
        // "default" is the catalog's stand-in for "whatever Codex picks": never send it as a
        // model name (a ChatGPT login rejects it); use the model the thread reported instead.
        let requestedModel = input.model == "default" ? nil : input.model
        if let model = requestedModel ?? activeModel {
            activeModel = model
            params["model"] = .string(model)
            params["collaborationMode"] = [
                "mode": input.interactionMode == .plan ? "plan" : "default",
                "settings": [
                    "model": .string(model),
                    "reasoning_effort": .optional(effort),
                    "developer_instructions": .null,
                ],
            ]
        }
        let result = try await connection.request("turn/start", .object(params))
        if let id = result["turn"]?["id"]?.string { turnID = id }
    }
    func interrupt() async {
        guard let connection, let threadID, let turnID else { return }
        _ = try? await connection.request(
            "turn/interrupt",
            [
                "threadId": .string(threadID),
                "turnId": .string(turnID),
            ])
    }
    func rollback(from targetID: String) async throws -> String? {
        guard let connection, let threadID else { throw ProviderError.notRunning }
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(30))
            if !Task.isCancelled { connection.close() }
        }
        defer { watchdog.cancel() }
        var cursor: String?
        var count = 0
        var found = false
        var previousID: String?
        repeat {
            let page = try await connection.request(
                "thread/turns/list",
                [
                    "threadId": .string(threadID), "cursor": .optional(cursor),
                    "limit": 100, "sortDirection": "desc", "itemsView": "notLoaded",
                ])
            guard let turns = page["data"]?.array else {
                throw ProviderError.failed("Codex did not return its conversation history.")
            }
            for turn in turns {
                guard let id = turn["id"]?.string else {
                    throw ProviderError.failed("Codex returned a turn without an ID.")
                }
                if found {
                    previousID = id
                    break
                }
                count += 1
                if id == targetID { found = true }
            }
            let next = page["nextCursor"]?.string
            guard next == nil || next != cursor else {
                throw ProviderError.failed("Codex could not page its conversation history.")
            }
            cursor = next
        } while cursor != nil && previousID == nil
        guard found else {
            throw ProviderError.failed("Codex could not find the selected turn. The conversation was kept.")
        }
        let result: JSONValue
        do {
            result = try await connection.request(
                "thread/rollback",
                [
                    "threadId": .string(threadID),
                    "numTurns": .int(count),
                ])
        } catch let error as RPCError where error.message.contains("paginated threads do not support thread/rollback") {
            return try await forkHistory(
                before: targetID, keeping: previousID, connection: connection, originalID: threadID)
        }
        guard result["thread"]?["id"]?.string == threadID,
            let remaining = result["thread"]?["turns"]?.array,
            !remaining.contains(where: { $0["id"]?.string == targetID }),
            remaining.last?["id"]?.string == previousID
        else {
            throw ProviderError.failed("Codex did not confirm the requested conversation rollback.")
        }
        turnID = nil
        return threadID
    }

    private func forkHistory(
        before targetID: String, keeping previousID: String?, connection: JSONRPCConnection, originalID: String
    ) async throws -> String? {
        guard let previousID else {
            _ = try await connection.request("thread/archive", ["threadId": .string(originalID)])
            threadID = nil
            turnID = nil
            return nil
        }
        var params = threadParameters
        params["threadId"] = .string(originalID)
        params["lastTurnId"] = .string(previousID)
        params["excludeTurns"] = true
        let result = try await connection.request("thread/fork", .object(params))
        guard let id = result["thread"]?["id"]?.string, id != originalID else {
            throw ProviderError.failed("Codex did not create a conversation at the revert point.")
        }
        do {
            let page = try await connection.request(
                "thread/turns/list",
                [
                    "threadId": .string(id), "limit": 1, "sortDirection": "desc", "itemsView": "notLoaded",
                ])
            guard let turns = page["data"]?.array,
                turns.first?["id"]?.string == previousID,
                turns.first?["id"]?.string != targetID
            else {
                throw ProviderError.failed("Codex did not confirm the reverted conversation history.")
            }
            _ = try await connection.request("thread/archive", ["threadId": .string(originalID)])
        } catch {
            _ = try? await connection.request("thread/archive", ["threadId": .string(id)])
            throw error
        }
        threadID = id
        turnID = nil
        activeModel = result["model"]?.string ?? activeModel
        return id
    }

    func resolveApproval(_ requestID: String, optionID: String) {
        guard let pending = pendingRequests.removeValue(forKey: requestID) else { return }
        switch pending {
        case .decision(let id, let payloads):
            connection?.respond(to: id, result: ["decision": payloads[optionID] ?? "cancel"])
        case .permissions(let id, let requested):
            if optionID == "turn" || optionID == "session" {
                connection?.respond(to: id, result: ["permissions": requested, "scope": .string(optionID)])
            } else {
                connection?.respond(to: id, result: ["permissions": [:], "scope": "turn"])
            }
        case .question(let id):
            connection?.respond(to: id, result: ["answers": [:]])
        case .toolElicitation(let id):
            if optionID == "accept" {
                connection?.respond(to: id, result: ["action": "accept", "content": [:]])
            } else {
                connection?.respond(to: id, result: ["action": "decline"])
            }
        }
        onEvent?(.requestResolved(id: requestID))
    }
    func answerQuestion(_ requestID: String, answers: [String: [String]]) {
        guard case .question(let id)? = pendingRequests.removeValue(forKey: requestID) else { return }
        var payload: [String: JSONValue] = [:]
        for (questionID, values) in answers {
            payload[questionID] = ["answers": .array(values.map(JSONValue.string))]
        }
        connection?.respond(to: id, result: ["answers": .object(payload)])
        onEvent?(.requestResolved(id: requestID))
    }
    func stop() {
        isStopping = true
        connection?.close()
    }
    /// `mcp_servers.<name>.enabled=false`, the documented way to switch one server off from the
    /// command line (learn.chatgpt.com/docs/config-file/config-advanced, "One-off overrides").
    nonisolated static func disableOverride(for name: String) -> String {
        "mcp_servers.\(MCPProviderConfig.tomlKeyComponent(name)).enabled=false"
    }

    /// The MCP servers defined in the user's own Codex config, to switch off for this session.
    ///
    /// `codex mcp list --json` also lists servers that installed plugins bundle (cua_repl,
    /// codex_app, ...). A dotted `enabled=false` for one of those creates a server entry with no
    /// transport and Codex refuses to start ("invalid transport"); those are switched off by
    /// `plugins._default.enabled=false` instead. So each name is kept only when Codex accepts
    /// the override for it. Fails closed when the list itself cannot be read: never launch with
    /// an unknown personal tool set.
    static func userMCPServers(
        executable: URL,
        environment: [String: String],
        runner: @escaping CodexMCPCommandRunner = CodexMCPDiscovery.run
    ) async throws -> [String] {
        try await Task.detached(priority: .userInitiated) {
            try CodexMCPDiscovery.userServers(executable: executable, environment: environment, runner: runner)
        }.value
    }

    static func localizedMCPDiscoveryError(
        _ error: CodexMCPDiscoveryError,
        localizer: OnDeviceLocalizer?
    ) -> String {
        let key: String
        let fallback: String
        let arguments: [String: String]
        switch error {
        case .launchFailed:
            key = "native.assistant.codex.mcpDiscovery.launchFailed"
            fallback = "Could not launch Codex while checking its MCP servers."
            arguments = [:]
        case .timedOut:
            key = "native.assistant.codex.mcpDiscovery.timedOut"
            fallback = "Codex took too long to check its MCP servers."
            arguments = [:]
        case .exitCode(let status):
            key = "native.assistant.codex.mcpDiscovery.exitCode"
            fallback = "Codex could not check its MCP servers (exit code {status})."
            arguments = ["status": String(status)]
        case .nodeMissing:
            key = "native.assistant.codex.mcpDiscovery.nodeMissing"
            fallback = "pnpm could not find Node.js while checking Codex MCP servers."
            arguments = [:]
        case .invalidJSON:
            key = "native.assistant.codex.mcpDiscovery.invalidJSON"
            fallback = "Codex returned invalid data while listing its MCP servers."
            arguments = [:]
        }
        var message = localizer?(key, arguments) ?? fallback
        for (name, value) in arguments {
            message = message.replacingOccurrences(of: "{\(name)}", with: value)
        }
        return message
    }

    private static func connect(
        executable: URL,
        arguments: [String],
        directory: URL,
        environment: [String: String],
        configure: (JSONRPCConnection) -> Void
    ) async throws -> JSONRPCConnection {
        print("Codex argv: " + ([executable.path] + arguments).map { "'\($0)'" }.joined(separator: " "))
        let process = StdioProcess(
            executable: executable, arguments: arguments, directory: directory, environment: environment)
        let connection = JSONRPCConnection(process: process, sendsVersion: false)
        configure(connection)
        try connection.start()
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { connection.close() }
        }
        defer { watchdog.cancel() }
        do {
            _ = try await connection.request(
                "initialize",
                [
                    "clientInfo": ["name": "mcvector-assistant", "title": "MC-Vector Assistant", "version": "1.0"],
                    "capabilities": ["experimentalApi": true],
                ])
        } catch {
            connection.close()
            throw error
        }
        connection.notify("initialized")
        return connection
    }

    static func loadModelCatalog(
        executable: URL,
        directory: URL,
        environment: [String: String]
    ) async throws -> [ModelOption] {
        let connection = try await connect(
            executable: executable,
            arguments: ["app-server"],
            directory: directory,
            environment: environment,
            configure: { _ in }
        )
        let watchdog = Task {
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled { connection.close() }
        }
        defer {
            watchdog.cancel()
            connection.close()
        }

        var cursor: String?
        var seenCursors = Set<String>()
        var models: [ModelOption] = []
        repeat {
            var params: [String: JSONValue] = ["limit": .int(100), "includeHidden": .bool(false)]
            if let cursor { params["cursor"] = .string(cursor) }
            let response = try await connection.request("model/list", .object(params))
            models.append(contentsOf: Self.modelOptions(from: response))
            cursor = response["nextCursor"]?.string
            if let cursor, !seenCursors.insert(cursor).inserted { break }
        } while cursor != nil && seenCursors.count < 10
        return Self.uniqueModels(models)
    }

    static func modelOptions(from response: JSONValue) -> [ModelOption] {
        uniqueModels(
            (response["data"]?.array ?? response["models"]?.array ?? []).compactMap { item in
                guard item["hidden"]?.bool != true,
                    let id = item["id"]?.string ?? item["model"]?.string,
                    !id.isEmpty
                else { return nil }
                let effortItems = item["supportedReasoningEfforts"]?.array ?? []
                let efforts = effortItems.compactMap { effort in
                    effort.string ?? effort["reasoningEffort"]?.string
                }
                return ModelOption(
                    id: id,
                    name: item["displayName"]?.string ?? id,
                    // As Droppy Code read it: the Models page shows it under the name.
                    detail: item["description"]?.string,
                    efforts: efforts,
                    defaultEffort: item["defaultReasoningEffort"]?.string,
                    isDefault: item["isDefault"]?.bool ?? false
                )
            })
    }

    private static func uniqueModels(_ models: [ModelOption]) -> [ModelOption] {
        var seen = Set<String>()
        return models.filter { seen.insert($0.id).inserted }
    }
    var threadParameters: [String: JSONValue] {
        let policy = policySettings(configuration.runtimeMode)
        var params: [String: JSONValue] = [
            "cwd": .string(workingDirectory), "approvalPolicy": policy.approvalPolicy, "sandbox": policy.sandbox,
            "approvalsReviewer": policy.reviewer,
        ]
        if let model = configuration.model, model != "default" { params["model"] = .string(model) }
        var config: [String: JSONValue] = [:]
        if let policy = configuration.toolPolicy {
            config = MCPProviderConfig.codexThreadConfig(policy).object ?? [:]
            if !policy.instructions.isEmpty { params["developerInstructions"] = .string(policy.instructions) }
            // A thread's config is rebuilt from the user's config.toml plus this `config`; the
            // launch-time `-c` disables did not reach it (node_repl and droppy were still in the
            // thread's tools). Repeat them here, as bare `enabled = false` merged into each entry.
            if !disabledUserServers.isEmpty, case .object(var servers)? = config["mcp_servers"] {
                for name in disabledUserServers where servers[name] == nil {
                    servers[name] = .object(["enabled": .bool(false)])
                }
                config["mcp_servers"] = .object(servers)
            }
        }
        if !config.isEmpty { params["config"] = .object(config) }
        return params
    }
    private func handleNotification(_ method: String, _ params: JSONValue) {
        if let eventThread = params["threadId"]?.string, let threadID, eventThread != threadID { return }
        let sink: (ProviderEvent) -> Void = { [weak self] in self?.onEvent?($0) }
        switch method {
        case "turn/started":
            let id = params["turn"]?["id"]?.string
            turnID = id
            sink(.turnStarted(providerTurnID: id))
        case "item/started":
            if let item = params["item"] { itemStarted(item, sink: sink) }
        case "item/completed":
            if let item = params["item"] { itemCompleted(item, sink: sink) }
        case "item/agentMessage/delta":
            if let id = params["itemId"]?.string, let delta = params["delta"]?.string {
                sink(.messageDelta(id: id, text: delta))
            }
        case "item/reasoning/summaryTextDelta", "item/reasoning/textDelta":
            if let id = params["itemId"]?.string, let delta = params["delta"]?.string {
                sink(.reasoningDelta(id: id, text: delta))
            }
        case "item/reasoning/summaryPartAdded":
            if let id = params["itemId"]?.string, let index = params["summaryIndex"]?.int, index > 0 {
                sink(.reasoningDelta(id: id, text: "\n\n"))
            }
        case "item/commandExecution/outputDelta":
            if let id = params["itemId"]?.string, let delta = params["delta"]?.string {
                sink(.toolOutput(id: id, text: delta))
            }
        case "item/plan/delta":
            if let id = params["itemId"]?.string, let delta = params["delta"]?.string {
                sink(.planDelta(id: id, text: delta))
            }
        case "turn/plan/updated":
            let steps = (params["plan"]?.array ?? []).compactMap { step -> TodoStep? in
                guard let text = step["step"]?.string else { return nil }
                let status: TodoStep.Status =
                    switch step["status"]?.string {
                    case "completed": .done
                    case "inProgress": .active
                    default: .pending
                    }
                return TodoStep(text: text, status: status)
            }
            sink(.todos(steps))
        case "thread/tokenUsage/updated":
            if let usage = params["tokenUsage"], let last = usage["last"] {
                sink(
                    .usage(
                        ContextUsage(
                            usedTokens: last["totalTokens"]?.int ?? 0, windowTokens: usage["modelContextWindow"]?.int)))
            }
        case "error":
            if params["willRetry"]?.bool == true {
                let message = Self.errorMessage(params["error"])
                onEvent?(.notice(Notice(level: .warning, message: "\(message) Retrying.")))
            }
        case "turn/completed":
            let turn = params["turn"]
            let status: TurnStatus =
                switch turn?["status"]?.string {
                case "interrupted": .interrupted
                case "failed": .failed
                default: .completed
                }
            let error = turn?["error"].flatMap { $0.isNull ? nil : Self.errorMessage($0) }
            turnID = nil
            sink(.turnCompleted(status: status, error: error))
        case "serverRequest/resolved":
            if let raw = params["requestId"], let id = RPCID(raw), pendingRequests.removeValue(forKey: id.key) != nil {
                onEvent?(.requestResolved(id: id.key))
            }
        case "thread/compacted":
            sink(.notice(Notice(level: .info, message: "Context compacted.")))
        default:
            break
        }
    }
    private func itemStarted(_ item: JSONValue, sink: (ProviderEvent) -> Void) {
        guard let id = item["id"]?.string else { return }
        switch item["type"]?.string {
        case "agentMessage":
            sink(.messageDelta(id: id, text: item["text"]?.string ?? ""))
        case "reasoning":
            sink(.reasoningDelta(id: id, text: ""))
        case "plan":
            sink(.planDelta(id: id, text: item["text"]?.string ?? ""))
        case "userMessage": break
        case "hookPrompt", "functionCallOutput", "contextCompaction":
            break
        default:
            if let call = toolCall(from: item) { sink(.toolStarted(id: id, call: call)) }
        }
    }
    private func itemCompleted(_ item: JSONValue, sink: (ProviderEvent) -> Void) {
        guard let id = item["id"]?.string else { return }
        switch item["type"]?.string {
        case "agentMessage":
            sink(.messageCompleted(id: id, text: item["text"]?.string ?? ""))
        case "reasoning":
            let summary = (item["summary"]?.array ?? []).compactMap(\.string).joined(separator: "\n\n")
            let content = (item["content"]?.array ?? []).compactMap(\.string).joined(separator: "\n\n")
            sink(.reasoningCompleted(id: id, text: summary.isEmpty ? content : summary))
        case "plan":
            sink(.planCompleted(id: id, markdown: item["text"]?.string ?? ""))
        case "userMessage", "hookPrompt", "functionCallOutput", "contextCompaction":
            break
        default:
            if let call = toolCall(from: item) {
                sink(.toolStarted(id: id, call: call))
                sink(.toolUpdated(id: id, update: toolUpdate(from: item)))
            }
        }
    }
    private func toolCall(from item: JSONValue) -> ToolCall? {
        switch item["type"]?.string {
        case "commandExecution":
            let command = ToolTitles.unwrapShell(item["command"]?.string ?? "")
            let actions = item["commandActions"]?.array ?? []
            let kinds = Set(actions.compactMap { $0["type"]?.string })
            if kinds == ["read"], let path = actions.first?["path"]?.string {
                return ToolCall(
                    kind: .read, title: ToolTitles.relativePath(path, to: workingDirectory), detail: command)
            }
            if !kinds.isEmpty, kinds.isSubset(of: ["search", "listFiles"]) {
                return ToolCall(kind: .search, title: command)
            }
            return ToolCall(kind: .command, title: command)
        case "fileChange":
            let paths = (item["changes"]?.array ?? []).compactMap { $0["path"]?.string }
            let title =
                paths.count == 1 ? ToolTitles.relativePath(paths[0], to: workingDirectory) : "Edit \(paths.count) files"
            return ToolCall(kind: .edit, title: title)
        case "mcpToolCall":
            let server = item["server"]?.string ?? "MCP"
            let tool = item["tool"]?.string ?? "tool"
            let arguments = item["arguments"].map(\.compactString)
            return ToolCall(kind: .mcp, title: "\(server) · \(tool)", detail: arguments == "null" ? nil : arguments)
        case "dynamicToolCall":
            return ToolCall(kind: .other, title: item["tool"]?.string ?? "Tool")
        case "webSearch":
            return ToolCall(kind: .web, title: item["query"]?.string ?? "Web search")
        case "collabAgentToolCall", "subAgentActivity": return nil
        case "imageView":
            return ToolCall(
                kind: .read, title: ToolTitles.relativePath(item["path"]?.string ?? "Image", to: workingDirectory))
        case "imageGeneration":
            return ToolCall(kind: .other, title: item["revisedPrompt"]?.string ?? "Generate image")
        case "enteredReviewMode", "exitedReviewMode":
            return ToolCall(kind: .other, title: "Review", detail: item["review"]?.string)
        default:
            return nil
        }
    }
    private func toolUpdate(from item: JSONValue) -> ToolUpdate {
        var update = ToolUpdate()
        let rawStatus = item["status"]?.string
        switch item["type"]?.string {
        case "commandExecution":
            update.output = item["aggregatedOutput"]?.string
            update.exitCode = item["exitCode"]?.int
            update.status = Self.toolStatus(rawStatus, exitCode: update.exitCode)
        case "mcpToolCall":
            if let message = item["error"]?["message"]?.string {
                update.output = message
            } else if let content = item["result"]?["content"]?.array {
                update.output = content.compactMap { $0["text"]?.string }.joined(separator: "\n")
            }
            update.status = Self.toolStatus(rawStatus, exitCode: nil)
        case "webSearch", "imageView", "enteredReviewMode", "exitedReviewMode":
            update.status = .completed
        default:
            update.status = Self.toolStatus(rawStatus, exitCode: nil)
        }
        return update
    }
    private static func toolStatus(_ raw: String?, exitCode: Int?) -> ToolCall.Status {
        switch raw {
        case "inProgress": return .running
        case "failed", "interrupted": return .failed
        case "declined": return .declined
        default:
            if let exitCode, exitCode != 0 { return .failed }
            return .completed
        }
    }
    static func errorMessage(_ error: JSONValue?) -> String {
        guard let error else { return "Codex reported an error." }
        let raw = error["message"]?.string ?? error.displayText
        if let nested = JSONValue.parse(raw),
            let message = nested["error"]?["message"]?.string ?? nested["message"]?.string
        {
            return message
        }
        return raw
    }
    /// Reject requests before creating pending approvals or emitting a card. Missing or
    /// inconsistent tool identities fail closed when this session is MCP-only.
    func restrictedToolResponse(_ method: String, _ params: JSONValue) -> JSONValue? {
        guard configuration.toolPolicy?.disableBuiltInTools == true else { return nil }
        switch method {
        case "item/commandExecution/requestApproval", "item/fileChange/requestApproval":
            return ["decision": "decline"]
        case "item/permissions/requestApproval":
            return ["permissions": [:], "scope": "turn"]
        case "item/mcpToolCall/requestApproval", "item/tool/requestApproval":
            let tools = [params["tool"]?.string, params["toolName"]?.string].compactMap { $0 }
            let servers = [params["serverName"]?.string, params["server"]?.string].compactMap { $0 }
            let allowed =
                !tools.isEmpty && servers.allSatisfy { $0 == "mcvector" }
                && tools.allSatisfy { Self.isMCVectorTool($0, server: servers.first) }
            return allowed ? nil : ["decision": "decline"]
        case "mcpServer/elicitation/request":
            let meta = params["_meta"]
            guard meta?["codex_approval_kind"]?.string == "mcp_tool_call",
                Self.isMCVectorTool(meta?["tool_name"]?.string, server: params["serverName"]?.string)
            else {
                return ["action": "decline"]
            }
            return nil
        default:
            return nil
        }
    }

    private static func isMCVectorTool(_ tool: String?, server: String?) -> Bool {
        guard let tool, !tool.isEmpty else { return false }
        if let server, server != "mcvector" { return false }
        if tool.hasPrefix("mcp__") {
            return tool.hasPrefix("mcp__mcvector__") && tool.count > "mcp__mcvector__".count
        }
        return server == "mcvector"
    }

    func handleRequest(_ id: RPCID, _ method: String, _ params: JSONValue) {
        if let response = restrictedToolResponse(method, params) {
            connection?.respond(to: id, result: response)
            onEvent?(.notice(Notice(level: .warning, message: "MC-Vector 以外の道具は使えません。")))
            return
        }
        switch method {
        case "item/mcpToolCall/requestApproval", "item/tool/requestApproval":
            let (options, payloads) = decisionOptions(params["availableDecisions"]?.array, command: false)
            pendingRequests[id.key] = .decision(id, payloads: payloads)
            onEvent?(
                .approval(
                    ApprovalRequest(
                        id: id.key, kind: .tool,
                        title: params["tool"]?.string ?? params["toolName"]?.string ?? "MCP tool",
                        detail: params["reason"]?.string, options: options,
                        toolName: params["tool"]?.string ?? params["toolName"]?.string,
                        toolInput: params["arguments"] ?? params["input"], toolItemID: params["itemId"]?.string)))
        case "item/commandExecution/requestApproval":
            let (options, payloads) = decisionOptions(params["availableDecisions"]?.array, command: true)
            pendingRequests[id.key] = .decision(id, payloads: payloads)
            let command = params["command"]?.string.map(ToolTitles.unwrapShell) ?? "Command"
            onEvent?(
                .approval(
                    ApprovalRequest(
                        id: id.key,
                        kind: .command,
                        title: command,
                        detail: params["cwd"]?.string.map { ToolTitles.relativePath($0, to: workingDirectory) },
                        reason: params["reason"]?.string,
                        options: options,
                        toolItemID: params["itemId"]?.string
                    )))
        case "item/fileChange/requestApproval":
            let (options, payloads) = decisionOptions(nil, command: false)
            pendingRequests[id.key] = .decision(id, payloads: payloads)
            onEvent?(
                .approval(
                    ApprovalRequest(
                        id: id.key,
                        kind: .fileChange,
                        title: "Apply file changes",
                        detail: params["grantRoot"]?.string,
                        reason: params["reason"]?.string,
                        options: options,
                        toolItemID: params["itemId"]?.string
                    )))
        case "item/permissions/requestApproval":
            let requested = params["permissions"] ?? [:]
            pendingRequests[id.key] = .permissions(id, requested: requested)
            onEvent?(
                .approval(
                    ApprovalRequest(
                        id: id.key,
                        kind: .permissions,
                        title: Self.describePermissions(requested),
                        detail: nil,
                        reason: params["reason"]?.string,
                        options: [
                            .init(id: "turn", title: "Allow once", role: .approve),
                            .init(id: "session", title: "Allow for session", role: .approveAlways),
                            .init(id: "decline", title: "Decline", role: .decline),
                        ],
                        toolItemID: params["itemId"]?.string
                    )))
        case "item/tool/requestUserInput":
            let questions = (params["questions"]?.array ?? []).compactMap { question -> QuestionRequest.Question? in
                guard let questionID = question["id"]?.string else { return nil }
                return QuestionRequest.Question(
                    id: questionID,
                    header: question["header"]?.string ?? "",
                    prompt: question["question"]?.string ?? "",
                    choices: (question["options"]?.array ?? []).compactMap { option in
                        option["label"]?.string.map {
                            QuestionRequest.Choice(label: $0, detail: option["description"]?.string)
                        }
                    },
                    allowsMultiple: false,
                    allowsOther: question["isOther"]?.bool ?? false,
                    isSecret: question["isSecret"]?.bool ?? false
                )
            }
            pendingRequests[id.key] = .question(id)
            onEvent?(.question(QuestionRequest(id: id.key, questions: questions)))
        case "mcpServer/elicitation/request":
            let meta = params["_meta"]
            // Codex 0.174 asks for an MCP tool with approval_mode "prompt" through an
            // elicitation whose _meta names the tool and its arguments. Show it as the same
            // approval card a Claude can_use_tool request gets.
            if meta?["codex_approval_kind"]?.string == "mcp_tool_call", let tool = meta?["tool_name"]?.string {
                let server = params["serverName"]?.string ?? "mcp"
                pendingRequests[id.key] = .toolElicitation(id)
                onEvent?(
                    .approval(
                        ApprovalRequest(
                            id: id.key,
                            kind: .tool,
                            title: "mcp__\(server)__\(tool)",
                            detail: nil,
                            options: [
                                .init(id: "accept", title: "Approve", role: .approve),
                                .init(id: "decline", title: "Decline", role: .decline),
                            ],
                            toolName: "mcp__\(server)__\(tool)",
                            toolInput: meta?["tool_params"] ?? .object([:])
                        )))
            } else {
                connection?.respond(to: id, result: ["action": "decline"])
                let server = params["serverName"]?.string ?? "An MCP server"
                onEvent?(
                    .notice(
                        Notice(
                            level: .warning, message: "\(server) asked for input that the assistant cannot show yet.")))
            }
        default:
            connection?.respond(to: id, errorCode: -32601, message: "The assistant does not support \(method).")
        }
    }
    private func decisionOptions(_ available: [JSONValue]?, command: Bool) -> (
        [ApprovalRequest.Option], [String: JSONValue]
    ) {
        let decisions = available ?? ["accept", "acceptForSession", "decline", "cancel"]
        var options: [ApprovalRequest.Option] = []
        var payloads: [String: JSONValue] = [:]
        for decision in decisions {
            if let name = decision.string {
                let option: ApprovalRequest.Option? =
                    switch name {
                    case "accept": .init(id: name, title: "Approve", role: .approve)
                    case "acceptForSession": .init(id: name, title: "Approve for session", role: .approveAlways)
                    case "decline": .init(id: name, title: "Decline", role: .decline)
                    case "cancel": .init(id: name, title: "Stop turn", role: .cancel)
                    default: nil
                    }
                if let option {
                    options.append(option)
                    payloads[name] = decision
                }
            } else if command, decision["acceptWithExecpolicyAmendment"] != nil {
                options.append(.init(id: "amend", title: "Always allow", role: .approveAlways))
                payloads["amend"] = decision
            }
        }
        let order: [ApprovalRequest.Option.Role] = [.approve, .approveAlways, .decline, .cancel]
        options.sort { (order.firstIndex(of: $0.role) ?? 0) < (order.firstIndex(of: $1.role) ?? 0) }
        return (options, payloads)
    }
    private static func describePermissions(_ permissions: JSONValue) -> String {
        var parts: [String] = []
        if let write = permissions["fileSystem"]?["write"]?.array, !write.isEmpty {
            parts.append("Write to " + write.compactMap(\.string).joined(separator: ", "))
        }
        if let read = permissions["fileSystem"]?["read"]?.array, !read.isEmpty {
            parts.append("Read " + read.compactMap(\.string).joined(separator: ", "))
        }
        if permissions["network"]?["enabled"]?.bool == true {
            parts.append("Network access")
        }
        return parts.isEmpty ? "Additional permissions" : parts.joined(separator: " · ")
    }
    private func handleClose(_ tail: String) {
        let resolved = Array(pendingRequests.keys)
        pendingRequests.removeAll()
        for key in resolved { onEvent?(.requestResolved(id: key)) }
        guard !isStopping else { return }
        onEvent?(.exited(error: TextCleanup.lastLines(tail)))
    }
    private func policySettings(_ mode: RuntimeMode) -> PolicySettings {
        if configuration.toolPolicy?.disableBuiltInTools == true {
            return PolicySettings(
                approvalPolicy: "untrusted", sandbox: "read-only", sandboxPolicy: ["type": "readOnly"], reviewer: "user"
            )
        }
        return switch mode {
        case .supervised:
            PolicySettings(
                approvalPolicy: "untrusted", sandbox: "read-only", sandboxPolicy: ["type": "readOnly"], reviewer: "user"
            )
        case .autoAcceptEdits:
            PolicySettings(
                approvalPolicy: "on-request", sandbox: "workspace-write", sandboxPolicy: ["type": "workspaceWrite"],
                reviewer: "user")
        case .auto:
            PolicySettings(
                approvalPolicy: "on-request", sandbox: "workspace-write", sandboxPolicy: ["type": "workspaceWrite"],
                reviewer: "auto_review")
        case .fullAccess:
            PolicySettings(
                approvalPolicy: "never", sandbox: "danger-full-access", sandboxPolicy: ["type": "dangerFullAccess"],
                reviewer: "user")
        }
    }
}
