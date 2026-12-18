// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Retained title generation; removed commit messages and shell command execution. Not the original Droppy Code.
import Foundation

/// One-shot generation of thread titles through the selected provider with no tools.
enum TextGeneration {
    enum Engine: Sendable {
        case appleIntelligence
        case claude(executable: URL, environment: [String: String])
        case codex(executable: URL, environment: [String: String], model: String)
    }

    @MainActor
    static func threadTitle(for message: String, engine: Engine) async -> String? {
        if case .appleIntelligence = engine {
            #if canImport(FoundationModels)
                if #available(macOS 26, *), OnDeviceAvailability.current == .available,
                    let text = try? await SystemOnDeviceModel.title(
                        for: message, language: OnDeviceTitle.languageName(of: message)),
                    let title = OnDeviceTitle.title(from: text, request: message).flatMap(usable)
                {
                    return title
                }
            #endif
            return TextCleanup.singleLine(message, limit: 40).nilIfEmpty
        }
        let prompt = """
            Write a title for this Minecraft server conversation so the user can recognize it weeks later.
            Rules: 3 to 7 words, under 40 characters, sentence case, no quotes, no trailing punctuation.
            Name the subject and the outcome. Do not copy the request word for word.
            The request may be a word or two, or come with attachments; even then, reply with
            your single best title and nothing else. Never ask a question, never explain,
            never mention the request or the word title.
            Reply with the title only.

            Request:
            \(message.prefix(4_000))
            """
        guard let text = await run(prompt, engine: engine, directory: FileManager.default.temporaryDirectory) else {
            return nil
        }
        let cleaned = TextCleanup.singleLine(text, limit: 60)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*#. "))
        if let title = usable(cleaned) { return title }
        // A model that answers with a sentence usually puts the title on its first
        // non-empty line; that line is worth keeping on its own.
        let firstLine = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return firstLine.flatMap { usable($0.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*#. "))) }
    }

    /// A reply that reads as a title, or nil when the model answered with a sentence or a
    /// question instead - 'I need more context to create a meaningful title. What spec…'
    /// is one such reply that reached a chat's name.
    private static func usable(_ candidate: String) -> String? {
        let title = candidate.trimmed
        guard !title.isEmpty, title.count <= 64 else { return nil }
        guard title.split(whereSeparator: \.isWhitespace).count <= 9 else { return nil }
        guard !title.contains("\n"), !title.contains("?") else { return nil }
        guard let last = title.last, !":;,!…".contains(last) else { return nil }
        let lower = title.lowercased()
        let openers = [
            "i ", "i'", "sorry", "sure", "here", "please", "could you", "can you",
            "what ", "it seems", "it looks", "unfortunately", "there is no",
            "not enough", "need more", "maybe ", "the request", "this request",
        ]
        guard !openers.contains(where: { lower.hasPrefix($0) }) else { return nil }
        let phrases = ["more context", "meaningful title", "as an ai", "cannot", "can't", "unable to"]
        guard !phrases.contains(where: { lower.contains($0) }) else { return nil }
        return title
    }

    @MainActor
    private static func run(_ prompt: String, engine: Engine, directory: URL) async -> String? {
        let provider: ProviderKind
        let executable: URL
        let environment: [String: String]
        let model: String?
        switch engine {
        case .appleIntelligence:
            return nil
        case .claude(let path, let env):
            provider = .claude
            executable = path
            environment = env
            model = "haiku"
        case .codex(let path, let env, let name):
            provider = .codex
            executable = path
            environment = env
            model = name
        }
        let configuration = SessionConfiguration(
            provider: provider, executable: executable, workingDirectory: directory, environment: environment,
            model: model, runtimeMode: .supervised, interactionMode: .build,
            toolPolicy: AssistantToolPolicy(disableBuiltInTools: true))
        let session: any ProviderSession =
            provider == .claude
            ? ClaudeSession(configuration: configuration) : CodexSession(configuration: configuration)
        var output = ""
        let stream = AsyncStream<Bool> { continuation in
            session.onEvent = { event in
                switch event {
                case .messageDelta(_, let text): output += text
                case .messageCompleted(_, let text): if !text.isEmpty { output = text }
                case .turnCompleted, .exited:
                    continuation.yield(true)
                    continuation.finish()
                default: break
                }
            }
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(120))
            if !Task.isCancelled { session.stop() }
        }
        defer {
            timeout.cancel()
            session.stop()
        }
        do {
            _ = try await session.start()
            try await session.send(
                TurnInput(
                    text: prompt, images: [], model: model, effort: "low", runtimeMode: .supervised,
                    interactionMode: .build))
            for await _ in stream { break }
            return output.trimmed.nilIfEmpty
        } catch { return nil }
    }
}
