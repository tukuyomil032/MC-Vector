// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import Foundation
    import MCVectorAssistant

    @MainActor
    enum LiveToolsCheck {
        private static let fixtureID = "server-1"

        private struct Result: Encodable {
            let group: String
            let step: String
            let tool: String
            let prompt: String
            let setup: Bool
            var called = false
            var status = "notCalled"
            var callCount = 0
            var outputExcerpt = ""
            var replyExcerpt = ""
            var effect = "notApplicable"
            var effectDetail = ""
            var approvedNonTargetTools: [String] = []
            var elapsedSeconds = 0.0
            var issue: String?

            init(group: String, step: LiveToolScenarios.Step) {
                self.group = group
                self.step = step.id
                tool = step.tool
                prompt = step.prompt
                setup = step.isSetup
            }
        }

        private struct Report: Encodable {
            let provider: String
            let requestedModel: String?
            let timeoutSeconds: Double
            var results: [Result] = []
        }

        static func run(app: AppState, runtime: ServerRuntime, assistant: AssistantPresentation) async {
            let env = ProcessInfo.processInfo.environment
            defer { CaptureState.signal("[capture] ready: LIVE-tools") }
            let name = env["LIVE_PROVIDER"].flatMap { $0.isEmpty ? nil : $0 } ?? "claude"
            guard let provider = ProviderKind(rawValue: name),
                [.claude, .codex, .appleIntelligence].contains(provider)
            else {
                log("unknown LIVE_PROVIDER: \(name)")
                return
            }
            guard let path = env["MCVECTOR_DATA_DIR"], path.hasPrefix("/"),
                let java = env["MCVECTOR_DEBUG_JAVA"], !java.isEmpty
            else {
                log("LIVE-tools requires the capture data directory and stand-in Java")
                return
            }
            let data = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            guard app.servers.contains(where: { $0.id == fixtureID }),
                (try? String(contentsOf: data.appending(path: "servers/server-1/server.jar"), encoding: .utf8))
                    == "stand-in jar\n"
            else {
                log("missing fresh server-1 capture fixture")
                return
            }
            let dir =
                env["LIVE_REPORT_DIR"].flatMap { $0.isEmpty ? nil : $0 }.map {
                    URL(fileURLWithPath: $0, isDirectory: true)
                } ?? data.appending(path: "live-tools", directoryHint: .isDirectory)
            let file = dir.appending(path: "\(name).json")
            let timeout = Double(env["LIVE_TIMEOUT"] ?? "").flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? 240
            let model = env["LIVE_MODEL"].flatMap { $0.isEmpty ? nil : $0 }
            let catalog = Set(MCVectorToolCatalog.groups.flatMap { $0.tools.map(\.id) })
            let groups = LiveToolScenarios.selected(
                tools: filter(env["LIVE_TOOLS"]), groups: filter(env["LIVE_GROUPS"]),
                available: provider == .appleIntelligence ? LiveToolScenarios.appleTools : catalog)
            var report = Report(provider: name, requestedModel: model, timeoutSeconds: timeout)
            defer { write(report, to: file) }
            guard !groups.isEmpty else {
                log("no scenarios matched the filters")
                return
            }

            let settings = assistant.settings
            let savedProvider = settings.defaultProvider
            let savedModel = settings.lastModel(for: provider)
            let savedEffort = settings.lastEffort(for: provider)
            let savedPermissions = settings.toolPermissions
            settings.defaultProvider = provider
            // LIVE_EFFORT: the effort for this run (e.g. medium for Codex), put back afterwards.
            let effort = env["LIVE_EFFORT"].flatMap { $0.isEmpty ? nil : $0 } ?? savedEffort
            if model != nil || effort != savedEffort {
                settings.remember(model: model ?? savedModel, effort: effort, for: provider)
            }
            let selectedTools = Set(groups.flatMap { $0.steps.map(\.tool) })
            let allowed = (filter(env["LIVE_ALLOW"]) ?? []).intersection(catalog)
            for tool in selectedTools.union(allowed) {
                for key in ["mcp__mcvector__" + tool, tool]
                where allowed.contains(tool) || settings.permission(for: key) == .forbidden {
                    settings.setPermission(.approve, for: key)
                }
            }
            defer {
                settings.defaultProvider = savedProvider
                settings.remember(model: savedModel, effort: savedEffort, for: provider)
                settings.toolPermissions = savedPermissions
            }

            NSApp.activate()
            for window in NSApp.windows where window.identifier?.rawValue.hasPrefix(SettingsWindow.windowID) == true {
                window.close()
            }
            app.navigate(to: .dashboard)
            let sessions = AssistantSessions(
                app: app, runtime: runtime, settings: settings, store: ConversationStore(rootDirectory: data))
            assistant.sessionsStorage = sessions
            for group in groups {
                if group.id != "runtime", runtime.status(of: fixtureID) == "online" {
                    log("stopping fixture between groups")
                    await runtime.stop(fixtureID)
                }
                let results = await runGroup(
                    group, sessions: sessions, app: app, assistant: assistant, serverRuntime: runtime,
                    data: data, timeout: timeout)
                for result in results {
                    CaptureState.signal(
                        "[live-tool] \(name) \(result.tool) called=\(result.called) "
                            + "status=\(result.status) effect=\(result.effect)")
                }
                report.results.append(contentsOf: results)
                write(report, to: file)
            }
            if runtime.status(of: fixtureID) == "online" { await runtime.stop(fixtureID) }
        }

        private static func runGroup(
            _ group: LiveToolScenarios.Group, sessions: AssistantSessions, app: AppState,
            assistant: AssistantPresentation, serverRuntime: ServerRuntime, data: URL, timeout: Double
        ) async -> [Result] {
            var results = group.steps.map { Result(group: group.id, step: $0) }
            let serverID: String?
            switch group.binding {
            case .fixture: serverID = fixtureID
            case .unbound: serverID = nil
            case .clonedServer:
                await app.reloadServers(selectFirstIfMissing: false)
                guard
                    let clone = app.servers.first(where: {
                        $0.name == LiveToolScenarios.clonedServerName && $0.id != fixtureID
                    })
                else {
                    return blocked(results, reason: "fixture clone was not found")
                }
                serverID = clone.id
            }
            if let serverID { app.selectServer(serverID) } else { app.selectedServerID = nil }
            sessions.newConversation(for: serverID)
            assistant.isOpen = true
            log("group=\(group.id) server=\(serverID ?? "unbound")")
            guard let session = await readySession(sessions, serverID: serverID) else {
                return blocked(results, reason: "assistant session unavailable")
            }
            let runtime = session.runtime
            log("thread=\(session.threadID) model=\(runtime.thread?.model ?? "?")")
            var listedServerVersions: Set<String> = []
            for (index, step) in group.steps.enumerated() {
                if step.prepareRestore {
                    do { try LiveToolVerifier.prepareRestore(in: data) } catch {
                        results[index].effect = "fail(restore probe setup failed)"
                        results[index].issue = error.localizedDescription
                        continue
                    }
                }
                let before = snapshot(data: data, runtime: serverRuntime, app: app)
                let evidence = await send(step.prompt, target: step.tool, to: runtime, timeout: timeout)
                let output = evidence.calls.last?.output ?? ""
                results[index].called = !evidence.calls.isEmpty
                results[index].status = evidence.calls.last?.status.rawValue ?? "notCalled"
                results[index].callCount = evidence.calls.count
                results[index].replyExcerpt = evidence.reply
                results[index].elapsedSeconds = evidence.elapsed
                results[index].issue = evidence.issue
                results[index].approvedNonTargetTools = evidence.approvedNonTargetTools
                if step.tool == "list_server_versions" {
                    listedServerVersions = LiveToolVerifier.candidateVersions(in: output)
                }
                if evidence.calls.isEmpty {
                    results[index].effect = "fail(target tool missing from timeline)"
                } else {
                    results[index].effect = await verify(
                        step, output: output, before: before, data: data, runtime: serverRuntime, app: app,
                        availableVersions: listedServerVersions,
                        settleSeconds: min(2, max(0, timeout - evidence.elapsed))
                    ).description
                    results[index].effectDetail = effectDetail(
                        tool: step.tool, output: output, before: before,
                        after: snapshot(data: data, runtime: serverRuntime, app: app),
                        effect: results[index].effect)
                }
                results[index].outputExcerpt = String(output.prefix(300))
                if evidence.issue != nil {
                    await session.end()
                    for remaining in results.indices.dropFirst(index + 1) {
                        results[remaining].issue = "previous turn did not finish"
                    }
                    break
                }
            }
            return results
        }

        private struct Evidence {
            let calls: [ToolCall]
            let reply: String
            let elapsed: Double
            let issue: String?
            let approvedNonTargetTools: [String]
        }

        private static func send(
            _ prompt: String, target: String, to runtime: ChatRuntime, timeout: Double
        ) async -> Evidence {
            let baseline = Set(runtime.entries.map(\.id))
            let start = ProcessInfo.processInfo.systemUptime
            runtime.draft = ComposerDraft(text: prompt)
            runtime.send()
            log("sent: \(prompt)")
            var answered: Set<String> = []
            var approvedNonTargetTools: [String] = []
            var issue: String?
            while runtime.isRunning, ProcessInfo.processInfo.systemUptime - start < timeout {
                if !runtime.questions.isEmpty {
                    issue = "provider requested interactive input"
                    break
                }
                for card in runtime.approvals where answered.insert(card.id).inserted {
                    let toolName = bareName(card.toolName ?? card.title)
                    let option = card.options.first { $0.role == .approve }
                    if let option {
                        log("approving: \(card.title)")
                        if card.kind == .tool, toolName != target {
                            approvedNonTargetTools.append(toolName)
                            log("approved non-target tool: \(toolName)")
                        }
                        await runtime.resolveApproval(requestID: card.id, optionID: option.id)
                    }
                }
                try? await Task.sleep(for: .milliseconds(150))
            }
            if runtime.isRunning {
                issue = issue ?? "prompt timed out after \(timeout)s"
                log(issue ?? "")
                runtime.interrupt()
                for _ in 0..<85 where runtime.isRunning { try? await Task.sleep(for: .milliseconds(100)) }
            }
            let entries = runtime.entries.filter { !baseline.contains($0.id) }
            let calls = entries.compactMap { entry -> ToolCall? in
                guard case .tool(let call) = entry.item.content, bareName(call.title) == target else {
                    return nil
                }
                return call
            }
            let reply = entries.compactMap { entry -> String? in
                guard case .assistant(let message) = entry.item.content else { return nil }
                return message.text
            }.joined(separator: "\n")
            return Evidence(
                calls: calls, reply: String(reply.prefix(300)),
                elapsed: ProcessInfo.processInfo.systemUptime - start, issue: issue,
                approvedNonTargetTools: approvedNonTargetTools)
        }

        private static func verify(
            _ step: LiveToolScenarios.Step, output: String, before: LiveToolVerifier.Snapshot,
            data: URL, runtime: ServerRuntime, app: AppState, availableVersions: Set<String>, settleSeconds: Double
        ) async -> LiveToolVerifier.Effect {
            // Runtime events reach the app asynchronously, including when a provider finishes first.
            let runtimeAction = ["start_server", "stop_server", "restart_server", "send_command"].contains(step.tool)
            let deadline = ProcessInfo.processInfo.systemUptime + settleSeconds
            while true {
                await app.reloadServers(selectFirstIfMissing: false)
                let effect = LiveToolVerifier.effect(
                    tool: step.tool, stepID: step.id, output: output, before: before,
                    after: snapshot(data: data, runtime: runtime, app: app), availableVersions: availableVersions)
                guard runtimeAction, effect != .pass, ProcessInfo.processInfo.systemUptime < deadline else {
                    return effect
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }

        private static func snapshot(data: URL, runtime: ServerRuntime, app: AppState) -> LiveToolVerifier.Snapshot {
            LiveToolVerifier.snapshot(
                dataDirectory: data, appServers: app.servers, runtimeStatus: runtime.status(of: fixtureID),
                console: Dictionary(uniqueKeysWithValues: (runtime.logs[fixtureID] ?? []).map { ($0.id, $0.text) }))
        }

        private static func readySession(_ sessions: AssistantSessions, serverID: String?) async -> AssistantSession? {
            for _ in 0..<120 {
                switch sessions.state(for: serverID) {
                case .ready(let session): return session
                case .failed(let message):
                    log("session failed: \(message)")
                    return nil
                default: try? await Task.sleep(for: .milliseconds(500))
                }
            }
            log("session did not start in 60s")
            return nil
        }

        private static func blocked(_ results: [Result], reason: String) -> [Result] {
            log(reason)
            return results.map {
                var result = $0
                result.issue = reason
                return result
            }
        }

        private static func bareName(_ title: String) -> String {
            for prefix in ["mcp__mcvector__", "mcvector · "] where title.hasPrefix(prefix) {
                return String(title.dropFirst(prefix.count))
            }
            return title
        }

        private static func filter(_ value: String?) -> Set<String>? {
            value.map { Set($0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
        }

        private static func write(_ report: Report, to file: URL) {
            do {
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(report).write(to: file, options: .atomic)
                log("report=\(file.path)")
            } catch {
                log("report write failed: \(error.localizedDescription)")
            }
        }

        private static func log(_ text: String) { CaptureState.signal("[live] \(text)") }
    }
#endif
