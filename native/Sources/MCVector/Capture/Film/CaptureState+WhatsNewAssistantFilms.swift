// SPDX-License-Identifier: GPL-3.0-or-later

#if DEBUG
    import AIAssistantCore
    import AppKit
    import MCVectorAssistant
    import SwiftUI

    /// The two scenes of the new features that talk to the assistant.
    extension CaptureState {
        /// The assistant's field is at the bottom of the window, where the films fade away. So these
        /// scenes go on below the window, in the color they fade to. At the edge of the screen,
        /// popovers open above the field and stay inside the window.
        private static func stage(_ main: NSWindow) -> CGRect {
            guard let screen = main.screen?.visibleFrame else { return corner(of: main) }
            main.setFrameOrigin(CGPoint(x: screen.maxX - main.frame.width, y: screen.minY + 116))
            let area = corner(of: main, width: 1000)
            let floor = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
            floor.isReleasedWhenClosed = false
            main.hasShadow = false
            floor.backgroundColor = NSColor(WhatsNewCard.shade)
            floor.collectionBehavior = NSWindow.staysForFilm
            floor.order(.below, relativeTo: main.windowNumber)
            return area
        }

        /// Asks for a change of the server's settings, reads the card and approves it: the open
        /// file changes. Only the words are scripted, the card and the change are the real ones.
        static func filmNewAssistant(
            _ serverID: String, assistant: AssistantPresentation, in main: NSWindow
        ) async {
            await keepingSettings("assistant.") {
                guard #available(macOS 26, *), let session = await conversation(serverID, assistant: assistant) else {
                    return signal("[tour] FAIL no conversation")
                }
                let isJapanese = L10n.language == "ja"
                let prompt = isJapanese ? "今夜のイベント用に、定員を60人にして" : "Allow 60 players for tonight's event"
                let input: JSONValue = ["changes": ["max-players": "60"]]
                session.model.answerForCapture(in: session.threadID, title: isJapanese ? "イベントの準備" : "Event setup") {
                    other in
                    Task {
                        await pause(1.1)
                        let tool = "mcp__\(AssistantSessionFactory.mcpServerName)__update_server_properties"
                        guard await other.ask(tool: tool, input: input) else { return other.finish() }
                        await other.use(tool: tool, title: tool) {
                            _ = try await session.callToolForCapture("update_server_properties", arguments: input)
                        }
                        await other.say(
                            isJapanese
                                ? "定員を60人に変えました。次にサーバーを起動した時から有効です。"
                                : "The server now allows 60 players, from the next time it starts.",
                            seconds: 1.1)
                        other.finish()
                    }
                }
                await pause(1.5)
                let area = stage(main)
                let pointer = pointer(in: main, at: CGPoint(x: area.midX - 20, y: area.minY + 150))
                await film(area) {
                    guard await ask(prompt, every: isJapanese ? 0.08 : 0.045, with: pointer, in: main) else { return }
                    let approve = L10n.t("native.assistant.approval.option.approve")
                    guard await find(approve, in: main, attempts: 150, { buttons(approve, in: main).first }) != nil
                    else { return }
                    await pause(1.7)
                    guard let button = buttons(approve, in: main).first else {
                        return signal("[tour] FAIL the card left")
                    }
                    await pointer.move(to: button.pressPoint, seconds: 0.8)
                    await pause(0.1)
                    await pointer.click()
                    let done = await waitForCaptureCondition(attempts: 200) {
                        session.runtime.approvals.isEmpty && !session.runtime.isRunning
                    }
                    guard done else { return signal("[tour] FAIL the turn did not end") }
                    await pause(1.8)
                    pointer.fade(in: false)
                    await pause(0.4)
                }
            }
        }

        /// Switches to the model on this Mac and asks it something: the answer is its own.
        static func filmAppleIntelligence(
            _ serverID: String, assistant: AssistantPresentation, in main: NSWindow
        ) async {
            await keepingSettings("assistant.") {
                guard #available(macOS 26, *), let session = await conversation(serverID, assistant: assistant) else {
                    return signal("[tour] FAIL no conversation")
                }
                guard OnDeviceAvailability.current == .available else {
                    return signal("[tour] FAIL Apple Intelligence: \(OnDeviceAvailability.current)")
                }
                let model = session.model
                model.updateThread(session.threadID) {
                    $0.provider = .claude
                    $0.model = nil
                    $0.effort = nil
                }
                // A short list, as picked in the settings.
                await pause(5)
                let claude = model.providers.models(for: .claude).filter { !$0.isDefault }.prefix(2)
                let codex = model.providers.models(for: .codex).prefix(1)
                let apple = model.providers.models(for: .appleIntelligence)
                model.settings.modelList =
                    claude.map { ModelPin(provider: .claude, modelID: $0.id) }
                    + codex.map { ModelPin(provider: .codex, modelID: $0.id) }
                    + apple.map { ModelPin(provider: .appleIntelligence, modelID: $0.id) }
                let prompt = L10n.language == "ja" ? "入っているプラグインを一覧にしてください" : "List the installed plugins"
                await pause(1)
                let area = stage(main)
                let pointer = pointer(in: main, at: CGPoint(x: area.midX - 20, y: area.minY + 150))
                let name = model.providers.model(nil, for: .claude)?.resolvedChipName ?? "Claude"
                await film(area) {
                    pointer.fade(in: true)
                    await pause(0.35)
                    guard let chip = await find(name, in: main, { buttons(startingWith: name, in: main).first }) else {
                        return
                    }
                    await pointer.move(to: chip.pressPoint, seconds: 0.8)
                    await pointer.click()
                    guard let panel = await popover(over: main) else { return }
                    pointer.popover = panel
                    await pause(0.7)
                    // The effort's name is the way to the list of the models: the one button in the middle.
                    let title = elements(.button, in: panel).min {
                        abs($0.midX - panel.frame.midX) < abs($1.midX - panel.frame.midX)
                    }
                    guard let title else { return signal("[tour] FAIL no title") }
                    await pointer.move(to: title.center, seconds: 0.6)
                    await pointer.click()
                    await pause(0.7)
                    let apple = ProviderKind.appleIntelligence.displayName
                    guard let row = await find(apple, in: panel, { buttons(startingWith: apple, in: panel).first })
                    else { return }
                    await pointer.move(to: CGPoint(x: row.minX + 110, y: row.midY), seconds: 0.7)
                    await pause(0.15)
                    await pointer.click()
                    await pause(0.5)
                    guard model.thread(session.threadID)?.provider == .appleIntelligence else {
                        return signal("[tour] FAIL Apple Intelligence was not chosen")
                    }
                    panel.close()
                    pointer.popover = nil
                    main.looksActive()
                    await pause(0.3)
                    guard await ask(prompt, every: 0.07, with: pointer, in: main) else { return }
                    await pause(1.2)
                    // The model on this Mac thinks for a while: left out of the clip.
                    await leaveOut {
                        _ = await waitForCaptureCondition(attempts: 900) {
                            !session.runtime.isRunning || session.runtime.entries.contains { $0.kind == .assistant }
                        }
                    }
                    let answered = await waitForCaptureCondition(attempts: 200) { !session.runtime.isRunning }
                    guard answered else { return signal("[tour] FAIL no answer") }
                    // The answer is the model's own and differs each time: only one that names the
                    // plugins is worth showing. Otherwise the scene is recorded again.
                    let names = session.runtime.entries.contains {
                        guard case .assistant(let message) = $0.item.content else { return false }
                        return ["EssentialsX", "LuckPerms"].allSatisfy(message.text.contains)
                    }
                    guard names else {
                        return signal("[tour] FAIL not an answer: \(session.runtime.entries.map(\.item.content))")
                    }
                    for entry in session.runtime.entries {
                        signal("[capture] film answer \(entry.kind): \(entry.item.content)")
                    }
                    await pause(2.2)
                    pointer.fade(in: false)
                    await pause(0.4)
                }
            }
        }

        /// Writes a request into the assistant's field and sends it.
        private static func ask(
            _ words: String, every seconds: Double, with pointer: FilmPointer, in main: NSWindow
        ) async -> Bool {
            // The open file is a text area too: the assistant's is the one on the right.
            func composer() -> CGRect? { elements(.textArea, in: main).max { $0.maxX < $1.maxX } }
            guard let field = await find("composer", in: main, composer) else { return false }
            pointer.fade(in: true)
            await pointer.move(to: CGPoint(x: field.minX + 110, y: field.midY), seconds: 0.8)
            await pointer.click(isTracked: true)
            let inWindow = main.convertPoint(fromScreen: pointer.position)
            if let hit = main.contentView?.superview?.hitTest(inWindow), hit.acceptsFirstResponder {
                main.makeFirstResponder(hit)
            }
            await pause(0.2)
            await typeWords(words, in: main, every: seconds)
            await pause(0.3)
            let send = L10n.t("native.assistant.composer.send.label")
            guard let button = await find(send, in: main, { buttons(send, in: main).first }) else { return false }
            await pointer.move(to: button.center, seconds: 0.6)
            await pointer.click()
            return true
        }
    }
#endif
