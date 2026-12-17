// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained Claude stream-json sessions and per-thread tools; added a standalone model catalog query. Not the original Droppy Code.
import Foundation

@MainActor
final class ClaudeSession: ProviderSession {
    var onEvent: ((ProviderEvent) -> Void)?

    private struct StreamState {
        var messageID: String?
        var blockIDs: [Int: String] = [:]
        /// The CLI sends one API message as several `assistant` events, one block each
        /// (thinking, then text), every block at index 0 of its own event. Counting the
        /// blocks already seen gives each its place in the whole message, the index its
        /// stream events used.
        var assembledMessageID: String?
        var assembledBlocks = 0
    }

    private struct PendingTool {
        var name: String
        var input: JSONValue
    }

    private let configuration: SessionConfiguration
    private var process: StdioProcess?
    private var readTask: Task<Void, Never>?
    private var mcpConfigURL: URL?
    private var sessionID: String?
    private var stream = StreamState()
    private var pendingTools: [String: PendingTool] = [:]
    private var pendingControl = PendingReplies<JSONValue>()
    private var controlCounter = 0
    private var turnActive = false
    private var isInitializing = false
    private var hasEmittedAssistantText = false
    private var interruptRequested = false
    private var isStopping = false
    private var permissionMode: String
    private var activeModel: String?

    init(configuration: SessionConfiguration) {
        self.configuration = configuration
        permissionMode = Self.modeName(configuration.runtimeMode, configuration.interactionMode)
        activeModel = configuration.model
    }

    var isRunning: Bool { process?.isRunning ?? false }

    static func launchArguments(configuration: SessionConfiguration, sessionID: String, mcpConfigURL: URL?) -> [String]
    {
        let mode = modeName(configuration.runtimeMode, configuration.interactionMode)
        var arguments = [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages", "--permission-prompt-tool", "stdio",
            "--permission-mode", mode,
        ]
        if let effort = configuration.effort, !effort.isEmpty { arguments += ["--effort", effort] }
        if configuration.fastMode { arguments += ["--settings", #"{"fastMode":true}"#] }
        if let policy = configuration.toolPolicy {
            if policy.disableBuiltInTools { arguments += ["--tools", ""] }
            let automaticallyAllowed = policy.mcpServers.flatMap { server in
                policy.toolNames(with: .auto).map { MCPProviderConfig.claudeToolName(server: server.id, tool: $0) }
            }.sorted()
            if !automaticallyAllowed.isEmpty { arguments += ["--allowedTools"] + automaticallyAllowed }

            let forbidden = policy.mcpServers.flatMap { server in
                policy.toolNames(with: .forbidden).map { MCPProviderConfig.claudeToolName(server: server.id, tool: $0) }
            }.sorted()
            if !forbidden.isEmpty { arguments += ["--disallowedTools"] + forbidden }

            if !policy.instructions.isEmpty { arguments += ["--append-system-prompt", policy.instructions] }
        }
        if let mcpConfigURL {
            arguments += ["--mcp-config", mcpConfigURL.path, "--strict-mcp-config"]
        }
        if let resumeID = configuration.resumeID {
            arguments += ["--resume", resumeID]
            if let anchor = configuration.resumeAt { arguments += ["--resume-session-at", anchor] }
        } else {
            arguments += ["--session-id", sessionID]
        }
        #if DEBUG
            // Capture runs (debug builds): LIVE_CLAUDE_ARGS adds CLI options, e.g.
            // "--setting-sources project,local" so the user's own language setting and hooks do
            // not steer a scripted conversation (with LIVE_CLAUDE_ENV for CLAUDE.md).
            if let extra = ProcessInfo.processInfo.environment["LIVE_CLAUDE_ARGS"], !extra.isEmpty {
                arguments += extra.split(separator: " ").map(String.init)
            }
        #endif
        return arguments
    }

    func start() async throws -> String {
        guard let executable = configuration.executable else {
            throw ProviderError.notInstalled(configuration.provider)
        }
        let id = configuration.resumeID ?? UUID().uuidString.lowercased()
        do {
            mcpConfigURL = try MCPProviderConfig.writeSessionConfig(for: .claude, policy: configuration.toolPolicy)
        } catch {
            throw ProviderError.failed(
                "Could not write Claude's private MCP configuration: \(error.localizedDescription)")
        }
        let arguments = Self.launchArguments(configuration: configuration, sessionID: id, mcpConfigURL: mcpConfigURL)
        print("Claude argv: \(([executable.path] + arguments).map(Self.shellArgument).joined(separator: " "))")
        let process = StdioProcess(
            executable: executable,
            arguments: arguments,
            directory: configuration.workingDirectory,
            environment: configuration.environment
        )
        self.process = process
        do { try process.start() } catch {
            MCPProviderConfig.removeSessionConfig(mcpConfigURL)
            self.mcpConfigURL = nil
            throw error
        }
        let messages = process.messages
        readTask = Task { [weak self] in
            for await message in messages {
                guard let self else { return }
                handle(message)
            }
            self?.didClose()
        }
        sessionID = id
        isInitializing = true
        defer { isInitializing = false }
        let initialization = try await control(["subtype": "initialize", "hooks": .null])
        let initialModels = Self.models(initialization)
        if !initialModels.isEmpty { onEvent?(.models(initialModels, current: configuration.model)) }
        return id
    }

    func send(_ input: TurnInput) async throws {
        guard let process, process.isRunning else { throw ProviderError.notRunning }
        let requestedMode = Self.modeName(input.runtimeMode, input.interactionMode)
        if requestedMode != permissionMode {
            _ = try? await control(["subtype": "set_permission_mode", "mode": .string(requestedMode)])
            permissionMode = requestedMode
        }
        if input.model != activeModel {
            let requestedModel = input.model == "default" ? nil : input.model
            _ = try? await control(["subtype": "set_model", "model": .optional(requestedModel)])
            activeModel = input.model
        }
        var content: [JSONValue] = []
        if let context = input.contextPrefix {
            content.append(["type": "text", "text": .string(context)])
        }
        for (image, base64) in await Attachment.base64Images(input.images) {
            content.append([
                "type": "image",
                "source": ["type": "base64", "media_type": .string(image.mimeType), "data": .string(base64)],
            ])
        }
        content.append(["type": "text", "text": .string(input.text)])
        turnActive = true
        hasEmittedAssistantText = false
        interruptRequested = false
        onEvent?(.turnStarted(providerTurnID: nil))
        process.send([
            "type": "user",
            "session_id": .string(sessionID ?? ""),
            "message": ["role": "user", "content": .array(content)],
            "parent_tool_use_id": .null,
        ])
    }

    func interrupt() async {
        guard turnActive else { return }
        interruptRequested = true
        for requestID in pendingTools.keys {
            sendToolResponse(
                requestID, ["behavior": "deny", "message": "The user stopped the turn.", "interrupt": true])
            onEvent?(.requestResolved(id: requestID))
        }
        pendingTools.removeAll()
        _ = try? await control(["subtype": "interrupt"])
    }

    func resolveApproval(_ requestID: String, optionID: String) {
        guard let pending = pendingTools.removeValue(forKey: requestID) else { return }
        if optionID == "allow" || optionID == "always" {
            sendToolResponse(requestID, ["behavior": "allow", "updatedInput": pending.input])
        } else {
            sendToolResponse(requestID, ["behavior": "deny", "message": "The user declined this action."])
        }
        onEvent?(.requestResolved(id: requestID))
    }

    func answerQuestion(_ requestID: String, answers: [String: [String]]) {
        guard let pending = pendingTools.removeValue(forKey: requestID) else { return }
        var input = pending.input.object ?? [:]
        input["answers"] = .object(answers.mapValues { .string($0.joined(separator: ", ")) })
        sendToolResponse(requestID, ["behavior": "allow", "updatedInput": .object(input)])
        onEvent?(.requestResolved(id: requestID))
    }

    func stop() {
        isStopping = true
        process?.terminate()
        MCPProviderConfig.removeSessionConfig(mcpConfigURL)
        mcpConfigURL = nil
    }

    private func control(_ request: JSONValue) async throws -> JSONValue {
        guard let process else { throw ProviderError.notRunning }
        controlCounter += 1
        let requestID = "assistant-lab-control-\(controlCounter)"
        return try await pendingControl.register(requestID, timeout: .seconds(20)) {
            process.send(["type": "control_request", "request_id": .string(requestID), "request": request])
        }
    }

    private func sendToolResponse(_ requestID: String, _ response: JSONValue) {
        process?.send([
            "type": "control_response",
            "response": ["subtype": "success", "request_id": .string(requestID), "response": response],
        ])
    }

    func handle(_ message: JSONValue) {
        switch message["type"]?.string {
        case "control_response":
            guard let response = message["response"], let requestID = response["request_id"]?.string else { return }
            if response["subtype"]?.string == "error" {
                pendingControl.fail(
                    requestID, ProviderError.failed(response["error"]?.string ?? "Claude rejected the request."))
            } else {
                pendingControl.resolve(requestID, response["response"] ?? .null)
            }
        case "control_request": handleControlRequest(message)
        case "system": handleSystem(message)
        case "stream_event": handleStreamEvent(message["event"] ?? .null)
        case "assistant": handleAssistant(message)
        case "user": handleToolResults(message)
        case "result": handleResult(message)
        default: break
        }
    }

    private func handleSystem(_ message: JSONValue) {
        guard message["subtype"]?.string == "init" else { return }
        if let id = message["session_id"]?.string {
            sessionID = id
            onEvent?(.sessionReady(sessionID: id))
        }
        let models = Self.models(message)
        if !models.isEmpty { onEvent?(.models(models, current: configuration.model)) }
    }

    /// Asks a throwaway Claude Code process for the models it offers: the `models` list of
    /// its `initialize` control reply, the same list a session reports. Nothing is
    /// persisted (`--no-session-persistence`) and no tools or MCP servers load.
    static func loadModelCatalog(
        executable: URL,
        directory: URL,
        environment: [String: String],
        timeout: Duration = .seconds(30)
    ) async throws -> [ModelOption] {
        let process = StdioProcess(
            executable: executable,
            arguments: [
                "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                "--permission-prompt-tool", "stdio", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
            ],
            directory: directory,
            environment: environment
        )
        try process.start()
        let watchdog = Task {
            try? await Task.sleep(for: timeout)
            if !Task.isCancelled { process.terminate() }
        }
        defer {
            watchdog.cancel()
            process.terminate()
        }
        let requestID = "catalog-\(UUID().uuidString.lowercased())"
        process.send([
            "type": "control_request", "request_id": .string(requestID),
            "request": ["subtype": "initialize", "hooks": .null],
        ])
        for await message in process.messages {
            guard message["type"]?.string == "control_response",
                message["response"]?["request_id"]?.string == requestID
            else { continue }
            if message["response"]?["subtype"]?.string == "error" {
                throw ProviderError.failed(message["response"]?["error"]?.string ?? "Claude rejected the request.")
            }
            let models = Self.models(message["response"]?["response"] ?? .null)
            guard !models.isEmpty else { throw ProviderError.failed("Claude reported no models.") }
            return models
        }
        throw ProviderError.failed("Claude closed before it listed its models.")
    }

    static func models(_ initialization: JSONValue) -> [ModelOption] {
        (initialization["models"]?.array ?? []).compactMap { item -> ModelOption? in
            guard let id = item["value"]?.string else { return nil }
            return ModelOption(
                id: id,
                name: item["displayName"]?.string ?? id,
                detail: item["description"]?.string,
                efforts: (item["supportedEffortLevels"]?.array ?? []).compactMap(\.string),
                isDefault: id == "default",
                fastTier: item["supportsFastMode"]?.bool == true ? "fast" : nil
            )
        }
    }

    private func handleStreamEvent(_ event: JSONValue) {
        switch event["type"]?.string {
        case "message_start":
            stream.messageID = event["message"]?["id"]?.string ?? UUID().uuidString
            stream.blockIDs = [:]
        case "message_stop":
            // Blocks after this belong to a message that has not started yet; they are dropped.
            stream.messageID = nil
            stream.blockIDs = [:]
        case "content_block_start":
            guard let messageID = stream.messageID, let index = event["index"]?.int,
                let block = event["content_block"]
            else { return }
            let id = "\(messageID)-\(index)"
            if block["type"]?.string == "text" || block["type"]?.string == "thinking" { stream.blockIDs[index] = id }
            if block["type"]?.string == "tool_use", let toolID = block["id"]?.string {
                let name = block["name"]?.string ?? "Tool"
                onEvent?(.toolStarted(id: toolID, call: toolCall(name: name, input: [:])))
            }
        case "content_block_delta":
            guard let index = event["index"]?.int, let id = stream.blockIDs[index], let delta = event["delta"] else {
                return
            }
            switch delta["type"]?.string {
            case "text_delta":
                if let text = delta["text"]?.string {
                    if !text.isEmpty { hasEmittedAssistantText = true }
                    onEvent?(.messageDelta(id: id, text: text))
                }
            case "thinking_delta":
                if let text = delta["thinking"]?.string { onEvent?(.reasoningDelta(id: id, text: text)) }
            default: break
            }
        default: break
        }
    }

    private func handleAssistant(_ message: JSONValue) {
        guard let body = message["message"], let content = body["content"]?.array else { return }
        let messageID = body["id"]?.string ?? UUID().uuidString
        if let uuid = message["uuid"]?.string { onEvent?(.assistantMessageID(uuid)) }
        if stream.assembledMessageID != messageID {
            stream.assembledMessageID = messageID
            stream.assembledBlocks = 0
        }
        let offset = stream.assembledBlocks
        stream.assembledBlocks += content.count
        let streamed = stream.messageID == messageID
        for (local, block) in content.enumerated() {
            let index = offset + local
            let blockID = (streamed ? stream.blockIDs[index] : nil) ?? "\(messageID)-\(index)"
            switch block["type"]?.string {
            case "text":
                let text = block["text"]?.string ?? ""
                if !text.isEmpty { hasEmittedAssistantText = true }
                onEvent?(.messageCompleted(id: blockID, text: text))
            case "thinking": onEvent?(.reasoningCompleted(id: blockID, text: block["thinking"]?.string ?? ""))
            case "tool_use":
                guard let toolID = block["id"]?.string else { continue }
                let call = toolCall(name: block["name"]?.string ?? "Tool", input: block["input"] ?? .object([:]))
                onEvent?(.toolStarted(id: toolID, call: call))
            default: break
            }
        }
        // The stream's block ids stay until the message stops: the rest of this message
        // can still arrive as another `assistant` event (see `StreamState`).
    }

    private func handleToolResults(_ message: JSONValue) {
        for block in (message["message"]?["content"]?.array ?? []) where block["type"]?.string == "tool_result" {
            guard let id = block["tool_use_id"]?.string else { continue }
            onEvent?(
                .toolUpdated(
                    id: id,
                    update: ToolUpdate(
                        output: block["content"]?.string, status: block["is_error"]?.bool == true ? .failed : .completed
                    )))
        }
    }

    private func handleResult(_ message: JSONValue) {
        let errors = (message["errors"]?.array ?? []).compactMap(\.string).joined(separator: "\n")
        let isError = message["is_error"]?.bool ?? (message["subtype"]?.string != "success")
        if isInitializing, isError, let id = configuration.resumeID,
            Self.isMissingSession([message["result"]?.string ?? "", errors].joined(separator: "\n"), id: id)
        {
            pendingControl.failAll(ProviderError.resumeSessionMissing)
            return
        }
        turnActive = false
        if let usage = message["usage"] {
            let used = (usage["input_tokens"]?.int ?? 0) + (usage["output_tokens"]?.int ?? 0)
            if used > 0 { onEvent?(.usage(ContextUsage(usedTokens: used, windowTokens: nil))) }
        }
        if !isError, !hasEmittedAssistantText, let text = message["result"]?.string, !text.isEmpty {
            onEvent?(.messageCompleted(id: "result-\(UUID().uuidString.lowercased())", text: text))
        }
        hasEmittedAssistantText = false
        stream = StreamState()
        if interruptRequested {
            onEvent?(.turnCompleted(status: .interrupted, error: nil))
        } else if isError {
            onEvent?(.turnCompleted(status: .failed, error: message["result"]?.string ?? errors))
        } else {
            onEvent?(.turnCompleted(status: .completed, error: nil))
        }
        interruptRequested = false
    }

    private func handleControlRequest(_ message: JSONValue) {
        guard let requestID = message["request_id"]?.string, let request = message["request"] else { return }
        guard request["subtype"]?.string == "can_use_tool" else {
            process?.send([
                "type": "control_response",
                "response": [
                    "subtype": "error", "request_id": .string(requestID),
                    "error": "Unsupported Claude control request.",
                ],
            ])
            return
        }
        let name = request["tool_name"]?.string ?? "Tool"
        let input = request["input"] ?? .object([:])
        pendingTools[requestID] = PendingTool(name: name, input: input)
        if name == "AskUserQuestion" {
            let questions = (input["questions"]?.array ?? []).compactMap { item -> QuestionRequest.Question? in
                guard let prompt = item["question"]?.string else { return nil }
                let choices = (item["options"]?.array ?? []).compactMap { option in
                    option["label"]?.string.map {
                        QuestionRequest.Choice(label: $0, detail: option["description"]?.string)
                    }
                }
                return QuestionRequest.Question(
                    id: prompt, header: item["header"]?.string ?? "", prompt: prompt, choices: choices,
                    allowsMultiple: item["multiSelect"]?.bool ?? false, allowsOther: true, isSecret: false)
            }
            onEvent?(.question(QuestionRequest(id: requestID, questions: questions)))
            return
        }
        let call = toolCall(name: name, input: input)
        let kind: ApprovalRequest.Kind = call.kind == .command ? .command : (call.kind == .edit ? .fileChange : .tool)
        let toolUseID = request["tool_use_id"]?.string
        onEvent?(
            .approval(
                ApprovalRequest(
                    id: requestID,
                    kind: kind,
                    title: call.title,
                    detail: call.detail,
                    reason: request["decision_reason"]?.string,
                    options: [
                        .init(id: "allow", title: "Approve", role: .approve),
                        .init(id: "deny", title: "Decline", role: .decline),
                    ],
                    toolName: name,
                    toolInput: input,
                    toolItemID: toolUseID
                )))
    }

    private func toolCall(name: String, input: JSONValue) -> ToolCall {
        let path = input["file_path"]?.string ?? input["path"]?.string
        return switch name {
        case "Bash", "BashOutput", "KillShell":
            ToolCall(
                kind: .command, title: input["command"]?.string ?? "Shell command", detail: input["description"]?.string
            )
        case "Read":
            ToolCall(
                kind: .read,
                title: path.map { ToolTitles.relativePath($0, to: configuration.workingDirectory.path) } ?? "Read file")
        case "Write", "Edit", "MultiEdit", "NotebookEdit":
            ToolCall(
                kind: .edit,
                title: path.map { ToolTitles.relativePath($0, to: configuration.workingDirectory.path) } ?? "Edit file")
        case "WebFetch", "WebSearch":
            ToolCall(kind: .web, title: input["url"]?.string ?? input["query"]?.string ?? name)
        default: ToolCall(kind: name.contains("__") ? .mcp : .other, title: name, detail: input["path"]?.string)
        }
    }

    private func didClose() {
        let reason = process?.errorTail.trimmed.nilIfEmpty
        if isInitializing, let id = configuration.resumeID, Self.isMissingSession(reason ?? "", id: id) {
            pendingControl.failAll(ProviderError.resumeSessionMissing)
        } else {
            pendingControl.failAll(ProviderError.failed(reason ?? "Claude exited."))
        }
        MCPProviderConfig.removeSessionConfig(mcpConfigURL)
        mcpConfigURL = nil
        guard !isStopping else { return }
        onEvent?(.exited(error: reason))
    }

    static func isMissingSession(_ message: String, id: String) -> Bool {
        message.split(whereSeparator: \.isNewline).contains {
            $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(
                "No conversation found with session ID: \(id)"
            ) == .orderedSame
        }
    }

    static func modeName(_ runtime: RuntimeMode, _ interaction: InteractionMode) -> String {
        if interaction == .plan { return "plan" }
        return switch runtime {
        case .supervised: "default"
        case .autoAcceptEdits: "acceptEdits"
        case .auto: "auto"
        case .fullAccess: "bypassPermissions"
        }
    }

    private static func shellArgument(_ value: String) -> String {
        guard !value.isEmpty else { return "''" }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
