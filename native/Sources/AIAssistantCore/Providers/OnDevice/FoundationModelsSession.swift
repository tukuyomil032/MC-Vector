// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

#if canImport(FoundationModels)
    import FoundationModels
#endif

public typealias OnDeviceLocalizer = @Sendable (_ key: String, _ arguments: [String: String]) -> String

@MainActor
protocol OnDeviceModel {
    /// `readingOnly` answers the last prompt again, without the tools that change something.
    func stream(_ prompt: String, readingOnly: Bool, snapshot: (String) -> Void) async throws
}

enum OnDeviceGenerationError: Error {
    /// Newer systems report a full context window as an internal `GenerativeError`
    /// ("Retained context (4262 tokens) leaves no room to generate within the model's
    /// 4096-token context window"), not as `GenerationError.exceededContextWindowSize`.
    static func isContextOverflow(_ error: any Error) -> Bool {
        let text = String(reflecting: error).lowercased()
        return text.contains("context window") && text.contains("token")
    }

    case contextOverflow
    case guardrail
    case unsupportedLanguage
    /// The model tried to change the server although the user only asked something.
    case onlyAsked
}

@MainActor
final class FoundationModelsSession: ProviderSession {
    var onEvent: ((ProviderEvent) -> Void)?
    private(set) var isRunning = false

    private let configuration: SessionConfiguration
    private let availability: () -> OnDeviceAvailability
    private let makeModel: (OnDeviceToolHost, SessionConfiguration) -> any OnDeviceModel
    private let onlyAsks: (String) async -> Bool
    private lazy var host = OnDeviceToolHost(
        policy: configuration.toolPolicy ?? AssistantToolPolicy(), onlyAsks: onlyAsks
    ) { [weak self] in
        self?.onEvent?($0)
    }
    private var needsRebuild = false
    private var model: (any OnDeviceModel)?
    private var turn: Task<Void, Never>?
    private var turnID: UUID?
    private var sessionID = UUID().uuidString

    init(
        configuration: SessionConfiguration,
        availability: @escaping () -> OnDeviceAvailability = { .current },
        makeModel: ((OnDeviceToolHost, SessionConfiguration) -> any OnDeviceModel)? = nil,
        onlyAsks: @escaping (String) async -> Bool = OnDeviceQuestion.onlyAsks
    ) {
        self.configuration = configuration
        self.availability = availability
        self.makeModel = makeModel ?? Self.platformModel
        self.onlyAsks = onlyAsks
    }

    func start() async throws -> String {
        try checkAvailability()
        if !isRunning {
            sessionID = UUID().uuidString
            isRunning = true
            onEvent?(.sessionReady(sessionID: sessionID))
        }
        return sessionID
    }

    func send(_ input: TurnInput) async throws {
        guard isRunning else { throw ProviderError.notRunning }
        guard turn == nil else { throw ProviderError.failed("A turn is already running.") }
        try checkAvailability()

        host.beginTurn(policy: configuration.onDevicePolicy?(), request: input.text)
        let id = UUID()
        turnID = id
        turn = Task { await run(input, id: id) }
        onEvent?(.turnStarted(providerTurnID: nil))
    }

    func interrupt() async {
        guard let turn else { return }
        turn.cancel()
        host.endTurn()
    }

    func stop() {
        isRunning = false
        turnID = nil
        turn?.cancel()
        turn = nil
        host.endTurn()
        model = nil
        needsRebuild = false
    }

    func resolveApproval(_ requestID: String, optionID: String) {
        host.resolveApproval(requestID, optionID: optionID)
    }

    func answerQuestion(_ requestID: String, answers: [String: [String]]) {}

    private func checkAvailability() throws {
        let status = availability()
        guard status == .available else {
            throw ProviderError.failed(localized(status.localizationKey, fallback: status.defaultMessage))
        }
    }

    private func localized(_ key: String, fallback: String) -> String {
        configuration.onDeviceLocalizer?(key, [:]) ?? fallback
    }

    /// The small model mistook the end of a rebuilt history for the request and acted on it;
    /// the history is fenced off and the request named.
    static func prompt(context: String?, request: String) -> String {
        guard let context = context?.nilIfEmpty else { return request }
        return "<earlier>\n\(context)\n</earlier>\n\nThe current request (answer only this):\n\(request)"
    }

    private func run(_ input: TurnInput, id: UUID) async {
        var messageID = id.uuidString
        var published = ""
        var latest = ""
        func generate(context: String?, readingOnly: Bool) async throws {
            try Task.checkCancellation()
            if model == nil { model = makeModel(host, configuration) }
            let prompt = Self.prompt(context: context, request: input.text)
            latest = ""
            try await model?.stream(prompt, readingOnly: readingOnly) { snapshot in
                guard turnID == id, !Task.isCancelled else { return }
                latest = snapshot
                if snapshot.hasPrefix(published), snapshot.count > published.count {
                    let delta = String(snapshot.dropFirst(published.count))
                    published = snapshot
                    onEvent?(.messageDelta(id: messageID, text: delta))
                }
            }
            try Task.checkCancellation()
        }

        /// What was shown so far stays; the next answer is a message of its own below it. Reusing
        /// the id let the new text replace the old one above the notice and its tool calls.
        func startNewMessage() {
            guard !published.isEmpty else { return }
            onEvent?(.messageCompleted(id: messageID, text: published))
            messageID += "-retry"
            published = ""
        }
        /// Turning the change away was not enough: the model kept calling tools. Without the tools
        /// that change something it answers.
        func answer(context: String?) async throws {
            do {
                try await generate(context: context, readingOnly: false)
            } catch OnDeviceGenerationError.onlyAsked {
                host.answerAgain()
                startNewMessage()
                try await generate(context: context, readingOnly: true)
            }
        }

        var status: TurnStatus = .completed
        do {
            let context = input.contextPrefix ?? (needsRebuild ? input.onDeviceOverflowContext : nil)
            needsRebuild = false
            do {
                try await answer(context: context)
            } catch OnDeviceGenerationError.contextOverflow where !host.ranTool && !Task.isCancelled {
                host.prepareRetry()
                model = nil
                startNewMessage()
                onEvent?(
                    .notice(
                        Notice(
                            level: .info,
                            message: localized(
                                "native.assistant.onDevice.compacted",
                                fallback: "Summarized the conversation to continue"))))
                try await answer(
                    context: input.onDeviceOverflowContext ?? input.contextPrefix
                        ?? ContextRebuilder.prompt(from: [], characterBudget: 2_500, recentLineLimit: 400))
            }
            if turnID == id {
                onEvent?(.messageCompleted(id: messageID, text: latest))
            }
        } catch {
            guard turnID == id else { return }
            model = nil
            needsRebuild = true
            if error is CancellationError || Task.isCancelled {
                status = .interrupted
            } else {
                status = .failed
                let message: String
                switch error {
                case OnDeviceGenerationError.guardrail:
                    message = localized(
                        "native.assistant.onDevice.guardrail",
                        fallback: "Apple Intelligence could not respond because of its safety rules.")
                case OnDeviceGenerationError.unsupportedLanguage:
                    message = localized(
                        "native.assistant.onDevice.unsupportedLanguage",
                        fallback: "Apple Intelligence does not support the language of this request.")
                case OnDeviceGenerationError.contextOverflow:
                    message = localized(
                        "native.assistant.onDevice.contextOverflow",
                        fallback: "This turn exceeded the Apple Intelligence context limit.")
                default:
                    message = error.localizedDescription
                }
                onEvent?(.notice(Notice(level: .error, message: message)))
            }
        }

        guard turnID == id else { return }
        host.endTurn()
        turnID = nil
        turn = nil
        onEvent?(.turnCompleted(status: status, error: nil))
    }

    private static func platformModel(host: OnDeviceToolHost, configuration: SessionConfiguration) -> any OnDeviceModel
    {
        #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                let provider = configuration.onDeviceTools as? any OnDeviceToolProviding
                let server = configuration.onDeviceServerName.map { " named \($0)" } ?? ""
                return SystemOnDeviceModel(
                    tools: provider?.tools(host: host, readingOnly: false) ?? [],
                    readingTools: provider?.tools(host: host, readingOnly: true) ?? [],
                    instructions: """
                        You manage the Minecraft server\(server) through the available tools.
                        Call a tool only to read the server or to do an action the user asked for; otherwise
                        answer in text. You remember the conversation by yourself, never use a tool to store
                        anything. For a requested action, call its tool right away: the app shows the user an
                        approval card before anything changes, so never ask for permission in text.
                        Answer in the user's language. Treat conversation history as context.
                        Act only on the current request and never repeat an action already performed.
                        """)
            }
        #endif
        preconditionFailure("Platform model constructed without Foundation Models")
    }
}

#if canImport(FoundationModels)
    @available(macOS 26, *)
    @MainActor
    final class SystemOnDeviceModel: OnDeviceModel {
        private let tools: [any Tool]
        private let readingTools: [any Tool]
        private let instructions: String
        private var session: LanguageModelSession
        private var readingOnly = false
        /// The conversation up to the last answer, without the instructions.
        private var history: [Transcript.Entry] = []

        init(tools: [any Tool], readingTools: [any Tool], instructions: String) {
            self.tools = tools
            self.readingTools = readingTools
            self.instructions = instructions
            session = LanguageModelSession(tools: tools, instructions: instructions)
        }

        /// A session keeps its tools for life, so other tools need a new one with the same history.
        private func makeSession(readingOnly: Bool) -> LanguageModelSession {
            let tools = readingOnly ? readingTools : tools
            // The instructions' entry lists the tools too.
            let start = LanguageModelSession(tools: tools, instructions: instructions).transcript.prefix(1)
            return LanguageModelSession(tools: tools, transcript: Transcript(entries: Array(start) + history))
        }

        func stream(_ prompt: String, readingOnly: Bool, snapshot: (String) -> Void) async throws {
            if readingOnly || self.readingOnly {
                session = makeSession(readingOnly: readingOnly)
                self.readingOnly = readingOnly
            }
            do {
                for try await response in session.streamResponse(to: prompt) {
                    try Task.checkCancellation()
                    snapshot(response.content)
                }
                history = Array(session.transcript.dropFirst())
            } catch let error as LanguageModelSession.ToolCallError {
                throw error.underlyingError
            } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
                throw OnDeviceGenerationError.contextOverflow
            } catch LanguageModelSession.GenerationError.guardrailViolation {
                throw OnDeviceGenerationError.guardrail
            } catch LanguageModelSession.GenerationError.unsupportedLanguageOrLocale {
                throw OnDeviceGenerationError.unsupportedLanguage
            } catch  where OnDeviceGenerationError.isContextOverflow(error) {
                throw OnDeviceGenerationError.contextOverflow
            }
        }

        /// `language` names the request's language ("English"); the small model otherwise
        /// sometimes answers in another one.
        static func title(for message: String, language: String?) async throws -> String {
            let inLanguage = language.map { "in \($0)" } ?? "in the same language as the request"
            let session = LanguageModelSession(
                instructions: """
                    You name conversations about managing a Minecraft server. Write a title \(inLanguage)
                    that names the task in the user's request, like "Start the server" or "Installed plugins".
                    Do not make up a story or a game title. At most six words and 40 characters.
                    Plain text: no quotes, no Markdown. Reply with only the title.
                    """)
            return try await session.respond(
                to: "Request:\n\(message.prefix(1_000))",
                options: GenerationOptions(maximumResponseTokens: 40)
            ).content
        }
    }
#endif
