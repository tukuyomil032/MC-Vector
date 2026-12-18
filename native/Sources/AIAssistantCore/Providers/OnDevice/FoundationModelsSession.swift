// SPDX-License-Identifier: AGPL-3.0-only
import Foundation

#if canImport(FoundationModels)
    import FoundationModels
#endif

public typealias OnDeviceLocalizer = @Sendable (_ key: String, _ arguments: [String: String]) -> String

@MainActor
protocol OnDeviceModel {
    func stream(_ prompt: String, snapshot: (String) -> Void) async throws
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
}

@MainActor
final class FoundationModelsSession: ProviderSession {
    var onEvent: ((ProviderEvent) -> Void)?
    private(set) var isRunning = false

    private let configuration: SessionConfiguration
    private let availability: () -> OnDeviceAvailability
    private let makeModel: (OnDeviceToolHost, SessionConfiguration) -> any OnDeviceModel
    private lazy var host = OnDeviceToolHost(policy: configuration.toolPolicy ?? AssistantToolPolicy()) { [weak self] in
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
        makeModel: ((OnDeviceToolHost, SessionConfiguration) -> any OnDeviceModel)? = nil
    ) {
        self.configuration = configuration
        self.availability = availability
        self.makeModel = makeModel ?? Self.platformModel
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

        host.beginTurn(policy: configuration.onDevicePolicy?())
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
        func generate(context: String?) async throws {
            try Task.checkCancellation()
            if model == nil { model = makeModel(host, configuration) }
            let prompt = Self.prompt(context: context, request: input.text)
            latest = ""
            try await model?.stream(prompt) { snapshot in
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

        var status: TurnStatus = .completed
        do {
            let context = input.contextPrefix ?? (needsRebuild ? input.onDeviceOverflowContext : nil)
            needsRebuild = false
            do {
                try await generate(context: context)
            } catch OnDeviceGenerationError.contextOverflow where !host.ranTool && !Task.isCancelled {
                host.prepareRetry()
                model = nil
                // A reply cut off by the full window keeps what it showed; the retry answers as
                // a new message below the notice. Reusing the id let the retry's text replace the
                // cut-off one above the notice and its tool calls.
                if !published.isEmpty {
                    onEvent?(.messageCompleted(id: messageID, text: published))
                    messageID = "\(id.uuidString)-retry"
                    published = ""
                }
                onEvent?(
                    .notice(
                        Notice(
                            level: .info,
                            message: localized(
                                "native.assistant.onDevice.compacted",
                                fallback: "Summarized the conversation to continue"))))
                try await generate(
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
                let tools = (configuration.onDeviceTools as? any OnDeviceToolProviding)?.tools(host: host) ?? []
                let server = configuration.onDeviceServerName.map { " named \($0)" } ?? ""
                return SystemOnDeviceModel(
                    tools: tools,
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
        private let session: LanguageModelSession

        init(tools: [any Tool], instructions: String) {
            session = LanguageModelSession(tools: tools, instructions: instructions)
        }

        func stream(_ prompt: String, snapshot: (String) -> Void) async throws {
            do {
                for try await response in session.streamResponse(to: prompt) {
                    try Task.checkCancellation()
                    snapshot(response.content)
                }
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
