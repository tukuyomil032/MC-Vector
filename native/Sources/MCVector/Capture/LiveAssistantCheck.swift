// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import Foundation
    import MCVectorAssistant

    /// LIVE-assistant (debug builds): talks to the real Claude Code or Codex CLI through the
    /// assistant's panel, as a person would, and logs what happens, so the assistant can be
    /// checked without driving the UI. Then reports the capture ready, so the panel is captured.
    ///
    /// Environment: LIVE_PROVIDER (claude | codex), LIVE_MODEL (a model id, e.g. haiku or
    /// gpt-6-luna), LIVE_PROMPT (prompts separated by "||"), LIVE_ROUTE (the view to show,
    /// dashboard by default), LIVE_TIMEOUT (seconds per prompt, 180 by default).
    /// The model choice is put back afterwards, so the user's own choice is kept.
    @available(macOS 26, *)
    @MainActor
    enum LiveAssistantCheck {
        static func run(app: AppState, assistant: AssistantPresentation) async {
            let env = ProcessInfo.processInfo.environment
            func log(_ text: String) { CaptureState.signal("[live] \(text)") }
            defer { CaptureState.signal("[capture] ready: \(CaptureState.requestedID ?? "LIVE-assistant")") }
            NSApp.activate()
            // A Settings window restored from an earlier run would be captured instead of the main one.
            for window in NSApp.windows where window.identifier?.rawValue.hasPrefix(SettingsWindow.windowID) == true {
                window.close()
            }

            let provider: ProviderKind = env["LIVE_PROVIDER"] == "codex" ? .codex : .claude
            let settings = assistant.settings
            let savedProvider = settings.defaultProvider
            let savedModel = settings.lastModel(for: provider)
            let savedEffort = settings.lastEffort(for: provider)
            settings.defaultProvider = provider
            if let model = env["LIVE_MODEL"], !model.isEmpty {
                settings.remember(model: model, effort: savedEffort, for: provider)
            }
            // LIVE_ALLOW=delete_server,…: tools that are off by default, allowed (asking first) for this run.
            let allowed = (env["LIVE_ALLOW"] ?? "").split(separator: ",").map(String.init)
            let savedPermissions = allowed.map { ($0, settings.permission(for: $0)) }
            for tool in allowed { settings.setPermission(.approve, for: tool) }
            defer {
                settings.defaultProvider = savedProvider
                settings.remember(model: savedModel, effort: savedEffort, for: provider)
                for (tool, permission) in savedPermissions { settings.setPermission(permission, for: tool) }
            }

            app.navigate(to: AppRoute(rawValue: env["LIVE_ROUTE"] ?? "") ?? .dashboard)
            // LIVE_UNBOUND=1: no server selected, so the conversation can create one.
            if env["LIVE_UNBOUND"] == "1" { app.selectedServerID = nil }
            assistant.isOpen = true
            guard let session = await readySession(app: app, assistant: assistant, log: log) else { return }
            let runtime = session.runtime
            log("thread provider=\(runtime.thread?.provider.rawValue ?? "?") model=\(runtime.thread?.model ?? "?")")

            let timeout = Double(env["LIVE_TIMEOUT"] ?? "") ?? 180
            var logged = 0
            for prompt in (env["LIVE_PROMPT"] ?? "").components(separatedBy: "||") where !prompt.isEmpty {
                runtime.draft = ComposerDraft(text: prompt)
                runtime.send()
                log("sent: \(prompt)")
                let start = Date()
                try? await Task.sleep(for: .seconds(2))
                while Date().timeIntervalSince(start) < timeout, runtime.isRunning {
                    if let approval = runtime.approvals.first {
                        // LIVE_APPROVE=1 presses the card's approve button, as a person would;
                        // LIVE_APPROVE=create_backup,… only for those tools.
                        let rule = env["LIVE_APPROVE"] ?? ""
                        let approves =
                            rule == "1"
                            || rule.split(separator: ",").contains { approval.title.hasSuffix(String($0)) }
                        guard approves, let approve = approval.options.first(where: { $0.role == .approve })
                        else { break }
                        log("approving: \(approval.title)")
                        await runtime.resolveApproval(requestID: approval.id, optionID: approve.id)
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
                for entry in runtime.entries.dropFirst(logged) {
                    log("entry \(entry.kind): " + String(String(describing: entry.item.content).prefix(400)))
                }
                logged = runtime.entries.count
                for approval in runtime.approvals {
                    log(
                        "approval \(approval.kind): \(approval.title) — options: "
                            + approval.options.map(\.title).joined(separator: " / "))
                }
                let seconds = Int(Date().timeIntervalSince(start))
                log("turn ended after \(seconds)s running=\(runtime.isRunning) approvals=\(runtime.approvals.count)")
                // A waiting approval card is what gets captured; the next prompt would not run.
                if !runtime.approvals.isEmpty { break }
            }
            try? await Task.sleep(for: .seconds(1))
        }

        /// Waits for the selected server's conversation (the panel starts it).
        private static func readySession(
            app: AppState, assistant: AssistantPresentation, log: (String) -> Void
        ) async -> AssistantSession? {
            for _ in 0..<120 {
                if let sessions = assistant.sessionsStorage as? AssistantSessions {
                    switch sessions.state(for: app.selectedServer?.id) {
                    case .ready(let session): return session
                    case .failed(let message):
                        log("session failed: \(message)")
                        return nil
                    default: break
                    }
                }
                try? await Task.sleep(for: .milliseconds(500))
            }
            log("session did not start in 60s")
            return nil
        }
    }
#endif
