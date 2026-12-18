// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import Foundation
    import MCVectorAssistant

    /// LIVE-history (debug builds): checks the conversation history against the real CLI,
    /// one step per app launch, so "after a restart" really is a new process.
    ///
    /// LIVE_HISTORY_STEP: first (a new chat learns a word; saved and titled), resume (the
    /// app opens on a new chat, the earlier one is listed, reopened, and remembers the
    /// word), lost (the same after the CLI's session id was broken: carried over with a
    /// notice) or cleanup (deletes the conversation). LIVE_STATE_FILE keeps the thread id
    /// between launches. LIVE_PROVIDER and LIVE_MODEL as for LIVE-assistant; LIVE_HISTORY_PROMPT
    /// replaces the resume/lost question.
    @MainActor
    enum LiveHistoryCheck {
        static let word = "PINEAPPLE"

        static func run(app: AppState, runtime serverRuntime: ServerRuntime, assistant: AssistantPresentation) async {
            let env = ProcessInfo.processInfo.environment
            func log(_ text: String) { CaptureState.signal("[live] \(text)") }
            defer { CaptureState.signal("[capture] ready: LIVE-history") }
            NSApp.activate()

            let provider = ProviderKind(rawValue: env["LIVE_PROVIDER"] ?? "") ?? .claude
            let settings = assistant.settings
            let savedProvider = settings.defaultProvider
            let savedModel = settings.lastModel(for: provider)
            let savedEffort = settings.lastEffort(for: provider)
            settings.defaultProvider = provider
            if let model = env["LIVE_MODEL"], !model.isEmpty {
                settings.remember(model: model, effort: savedEffort, for: provider)
            }
            defer {
                settings.defaultProvider = savedProvider
                settings.remember(model: savedModel, effort: savedEffort, for: provider)
            }

            app.navigate(to: .dashboard)
            assistant.isOpen = true
            let sessions = assistant.sessions(app: app, runtime: serverRuntime)
            let serverID = app.selectedServer?.id
            let stateFile = URL(fileURLWithPath: env["LIVE_STATE_FILE"] ?? NSTemporaryDirectory() + "live-history-id")
            let step = env["LIVE_HISTORY_STEP"] ?? "first"
            log("step \(step) server=\(serverID ?? "unbound")")

            guard let fresh = await readySession(sessions, serverID: serverID, log: log) else { return }
            let freshID = sessions.selectedThreadID(for: serverID)
            log("opened on thread \(freshID?.uuidString ?? "?") entries=\(fresh.runtime.entries.count)")
            await sessions.refreshThreads(for: serverID)

            switch step {
            case "first":
                guard let id = freshID else { return }
                await send(
                    "Remember this secret word for later: \(word). Reply with just OK.", to: fresh.runtime, log: log)
                for _ in 0..<60 where fresh.runtime.isGeneratingTitle { try? await Task.sleep(for: .milliseconds(500)) }
                await sessions.refreshThreads(for: serverID)
                let listed = sessions.threads(for: serverID).first { $0.id == id }
                log("listed=\(listed != nil) title=\(listed?.title ?? "-") preview=\(listed?.preview ?? "-")")
                try? id.uuidString.write(to: stateFile, atomically: true, encoding: .utf8)
            case "resume", "lost":
                guard let saved = savedID(stateFile, log: log) else { return }
                let listed = sessions.threads(for: serverID).map(\.id)
                log("new chat on launch=\(freshID != saved) savedListed=\(listed.contains(saved))")
                log("listCount=\(listed.count)")
                let freshIsOnDisk = sessions.threads(for: serverID).contains { $0.id == freshID }
                log("empty new chat saved=\(freshIsOnDisk)")
                sessions.open(threadID: saved, for: serverID)
                guard let reopened = await readySession(sessions, serverID: serverID, log: log) else { return }
                let reselected = sessions.selectedThreadID(for: serverID) == saved
                log("reopened selected=\(reselected) restoredEntries=\(reopened.runtime.entries.count)")
                let before = reopened.runtime.entries.count
                // LIVE_HISTORY_PROMPT: a follow-up of your own instead of asking for the word
                // (release art of a carried-over chat); remembered= is then meaningless.
                let followUp = env["LIVE_HISTORY_PROMPT"].flatMap { $0.isEmpty ? nil : $0 }
                await send(
                    followUp ?? "What was the secret word I asked you to remember? Answer with the word only.",
                    to: reopened.runtime, log: log)
                let added = reopened.runtime.entries.dropFirst(before)
                let notices = added.filter { $0.kind == .notice }.map { String(describing: $0.item.content) }
                let replies = added.filter { $0.kind == .assistant }.map { String(describing: $0.item.content) }
                let remembered = replies.contains { $0.localizedCaseInsensitiveContains(word) }
                let continued = notices.contains { $0.contains(L10n.t("native.assistant.history.continued")) }
                log("remembered=\(remembered) continuedNotice=\(continued) notices=\(notices.count)")
            case "cleanup":
                guard let saved = savedID(stateFile, log: log) else { return }
                await sessions.delete(threadID: saved, serverID: serverID)
                await sessions.refreshThreads(for: serverID)
                log("deleted=\(!sessions.threads(for: serverID).contains { $0.id == saved })")
                try? FileManager.default.removeItem(at: stateFile)
            default:
                log("unknown step \(step)")
            }
            try? await Task.sleep(for: .seconds(1))
        }

        private static func savedID(_ file: URL, log: (String) -> Void) -> UUID? {
            guard let text = try? String(contentsOf: file, encoding: .utf8), let id = UUID(uuidString: text) else {
                log("no saved thread id in \(file.path)")
                return nil
            }
            return id
        }

        private static func send(_ prompt: String, to runtime: ChatRuntime, log: (String) -> Void) async {
            let before = runtime.entries.count
            runtime.draft = ComposerDraft(text: prompt)
            runtime.send()
            log("sent: \(prompt)")
            let start = Date()
            try? await Task.sleep(for: .seconds(2))
            while Date().timeIntervalSince(start) < 180, runtime.isRunning {
                // Nothing here should need approval; a card means the model reached for an action.
                // LIVE_APPROVE=1 approves it instead (a follow-up from LIVE_HISTORY_PROMPT that asks for one).
                if let approval = runtime.approvals.first {
                    guard ProcessInfo.processInfo.environment["LIVE_APPROVE"] == "1",
                        let approve = approval.options.first(where: { $0.role == .approve })
                    else {
                        log("unexpected approval: \(approval.title)")
                        break
                    }
                    log("approving: \(approval.title)")
                    await runtime.resolveApproval(requestID: approval.id, optionID: approve.id)
                }
                try? await Task.sleep(for: .seconds(1))
            }
            for entry in runtime.entries.dropFirst(before) {
                log("entry \(entry.kind): " + String(String(describing: entry.item.content).prefix(300)))
            }
            log("turn ended after \(Int(Date().timeIntervalSince(start)))s running=\(runtime.isRunning)")
        }

        private static func readySession(
            _ sessions: AssistantSessions, serverID: String?, log: (String) -> Void
        ) async -> AssistantSession? {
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
    }
#endif
