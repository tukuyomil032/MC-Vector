// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor
struct FoundationModelsSessionTests {
    /// What macOS reported when a long chat filled the window (recorded 2026-12-17).
    private struct GenerativeError: Error, CustomDebugStringConvertible {
        var debugDescription: String {
            "Provided 4,262 tokens, but the maximum allowed is 4,096.::inferenceFailed::Retained context "
                + "(4262 tokens) leaves no room to generate within the model's 4096-token context window"
        }
    }

    @Test func aRebuiltHistoryIsFencedOffFromTheRequest() {
        #expect(FoundationModelsSession.prompt(context: nil, request: "Hi") == "Hi")
        #expect(FoundationModelsSession.prompt(context: "", request: "Hi") == "Hi")
        let prompt = FoundationModelsSession.prompt(context: "User: start it", request: "Reply OK")
        #expect(prompt.hasPrefix("<earlier>\nUser: start it\n</earlier>"))
        #expect(prompt.hasSuffix("(answer only this):\nReply OK"))
    }

    @Test func theNewerFullWindowErrorCountsAsAnOverflow() {
        #expect(OnDeviceGenerationError.isContextOverflow(GenerativeError()))
        #expect(!OnDeviceGenerationError.isContextOverflow(CancellationError()))
        #expect(!OnDeviceGenerationError.isContextOverflow(URLError(.timedOut)))
    }

    private struct Model: OnDeviceModel {
        let respond: @MainActor (String, (String) -> Void) async throws -> Void

        var respondReading: @MainActor (String, (String) -> Void) async throws -> Void = { _, _ in
            Issue.record("Nothing was answered again")
        }

        func stream(_ prompt: String, readingOnly: Bool, snapshot: (String) -> Void) async throws {
            try await (readingOnly ? respondReading : respond)(prompt, snapshot)
        }
    }

    private func configuration() -> SessionConfiguration {
        SessionConfiguration(
            provider: .appleIntelligence, executable: nil, workingDirectory: URL(fileURLWithPath: "/"),
            environment: [:], runtimeMode: .supervised, interactionMode: .build,
            onDeviceLocalizer: { key, _ in key })
    }

    private func makeSession(
        makeModel: @escaping (OnDeviceToolHost, SessionConfiguration) -> any OnDeviceModel
    ) -> FoundationModelsSession {
        FoundationModelsSession(configuration: configuration(), availability: { .available }, makeModel: makeModel)
    }

    private func input(context: String? = nil) -> TurnInput {
        TurnInput(
            text: "Current question", onDeviceOverflowContext: context, images: [], model: nil, effort: nil,
            runtimeMode: .supervised, interactionMode: .build)
    }

    private func events(
        _ session: FoundationModelsSession, input: TurnInput, interruptAfterStart: Bool = false
    ) async throws -> [ProviderEvent] {
        let (stream, continuation) = AsyncStream<ProviderEvent>.makeStream()
        session.onEvent = { event in
            continuation.yield(event)
            if case .turnCompleted = event { continuation.finish() }
        }
        _ = try await session.start()
        try await session.send(input)
        var events: [ProviderEvent] = []
        for await event in stream {
            events.append(event)
            if interruptAfterStart, case .messageDelta = event { await session.interrupt() }
        }
        return events
    }

    @Test func plainReplyEventOrder() async throws {
        let session = makeSession { _, _ in
            Model { prompt, snapshot in
                #expect(prompt == "Current question")
                snapshot("Server")
                snapshot("Server is online.")
            }
        }
        let reply = try await events(session, input: input())
        try #require(reply.count == 6)
        guard case .sessionReady(let sessionID) = reply[0],
            case .turnStarted(nil) = reply[1],
            case .messageDelta(let messageID, "Server") = reply[2],
            case .messageDelta(let deltaID, " is online.") = reply[3],
            case .messageCompleted(let completedID, "Server is online.") = reply[4],
            case .turnCompleted(.completed, nil) = reply[5]
        else {
            Issue.record("Unexpected reply events")
            return
        }
        #expect(UUID(uuidString: sessionID) != nil)
        #expect(messageID == deltaID && messageID == completedID)
    }

    @Test func interruptCancelsStreaming() async throws {
        let session = makeSession { _, _ in
            Model { _, snapshot in
                snapshot("Partial")
                try await Task.sleep(for: .seconds(30))
                Issue.record("Interrupted model continued streaming")
            }
        }
        let reply = try await events(session, input: input(), interruptAfterStart: true)
        guard case .turnCompleted(.interrupted, nil) = reply.last else {
            Issue.record("Missing interrupted completion")
            return
        }
        #expect(!reply.contains { if case .messageCompleted = $0 { true } else { false } })
    }

    @Test(arguments: [false, true])
    func contextOverflowRetriesOnlyOnce(overflowAgain: Bool) async throws {
        var prompts: [String] = []
        var models = 0
        let session = makeSession { _, _ in
            models += 1
            let attempt = models
            return Model { prompt, snapshot in
                prompts.append(prompt)
                if attempt == 1 || overflowAgain { throw OnDeviceGenerationError.contextOverflow }
                snapshot("Recovered")
            }
        }
        let reply = try await events(session, input: input(context: "Rebuilt history"))
        #expect(models == 2)
        #expect(
            prompts == [
                "Current question",
                FoundationModelsSession.prompt(context: "Rebuilt history", request: "Current question"),
            ])
        #expect(reply.compactionNotices == 1)
        guard case .turnCompleted(let status, nil) = reply.last else {
            Issue.record("Missing turn completion")
            return
        }
        #expect(status == (overflowAgain ? .failed : .completed))
    }

    /// Seen on a real Mac: the window filled while the reply was streaming. The retry's reply
    /// must be a new message after the notice, not replace the cut-off one above it.
    @Test func overflowMidReplyKeepsTheCutOffTextAndAnswersBelowTheNotice() async throws {
        var models = 0
        let session = makeSession { _, _ in
            models += 1
            let attempt = models
            return Model { _, snapshot in
                if attempt == 1 {
                    snapshot("Here is a long")
                    throw OnDeviceGenerationError.contextOverflow
                }
                snapshot("Short answer")
            }
        }
        let reply = try await events(session, input: input(context: "Rebuilt history"))
        let shown = reply.compactMap { event -> String? in
            switch event {
            case .messageDelta(let id, let text): "delta \(id.hasSuffix("-retry") ? "retry" : "first") \(text)"
            case .messageCompleted(let id, let text):
                "done \(id.hasSuffix("-retry") ? "retry" : "first") \(text)"
            case .notice: "notice"
            default: nil
            }
        }
        #expect(
            shown == [
                "delta first Here is a long", "done first Here is a long", "notice",
                "delta retry Short answer", "done retry Short answer",
            ])
    }

    /// Turning the change away was not enough: the model went on calling tools for half a minute.
    @Test func aQuestionIsAnsweredAgainWithTheReadingToolsOnly() async throws {
        var judged: [String] = []
        var prompts: [String] = []
        var configuration = configuration()
        configuration.toolPolicy = AssistantToolPolicy(permissions: ["stop_server": .auto])
        let session = FoundationModelsSession(
            configuration: configuration, availability: { .available },
            makeModel: { host, _ in
                Model(
                    respond: { prompt, snapshot in
                        prompts.append(prompt)
                        snapshot("I will stop it")
                        _ = try await host.run(name: "stop_server", arguments: .null, mutates: true) { "Stopped" }
                        Issue.record("The server was changed")
                    },
                    respondReading: { prompt, snapshot in
                        prompts.append(prompt)
                        snapshot("It is stopped")
                    })
            },
            onlyAsks: {
                judged.append($0)
                return true
            })
        let reply = try await events(session, input: input(context: "Rebuilt history"))
        #expect(judged == ["Current question"], "Only the user's own message is judged")
        #expect(prompts == ["Current question", "Current question"])
        let messages = reply.compactMap { if case .messageCompleted(let id, let text) = $0 { (id, text) } else { nil } }
        #expect(messages.map(\.1) == ["I will stop it", "It is stopped"])
        #expect(Set(messages.map(\.0)).count == 2, "The answer does not replace what was shown")
        guard case .turnCompleted(.completed, nil) = reply.last else {
            Issue.record("Missing completion")
            return
        }
    }

    @Test func overflowAfterToolBodyNeverRetries() async throws {
        var models = 0
        let session = makeSession { host, _ in
            models += 1
            return Model { _, _ in
                let output = try await host.run(name: "get_server_status", arguments: .null, mutates: false) {
                    "Online"
                }
                #expect(output == "Online")
                throw OnDeviceGenerationError.contextOverflow
            }
        }
        let reply = try await events(session, input: input(context: "Rebuilt history"))
        #expect(models == 1)
        #expect(reply.compactionNotices == 0)
        guard case .turnCompleted(.failed, nil) = reply.last else {
            Issue.record("Missing failed completion")
            return
        }
    }

    @Test(arguments: [
        (OnDeviceGenerationError.guardrail, "native.assistant.onDevice.guardrail"),
        (.unsupportedLanguage, "native.assistant.onDevice.unsupportedLanguage"),
    ])
    func generationErrorsAreLocalized(error: OnDeviceGenerationError, key: String) async throws {
        let session = makeSession { _, _ in
            Model { _, _ in throw error }
        }
        let reply = try await events(session, input: input())
        #expect(
            reply.contains {
                if case .notice(let notice) = $0 { notice.level == .error && notice.message == key } else { false }
            })
    }

    @Test func availabilityIsRecheckedBeforeSend() async throws {
        var status = OnDeviceAvailability.available
        let session = FoundationModelsSession(
            configuration: configuration(),
            availability: { status },
            makeModel: { _, _ in
                Issue.record("Created a model after availability was lost")
                return Model { _, _ in }
            })

        _ = try await session.start()
        status = .modelNotReady
        await #expect(throws: ProviderError.self) { try await session.send(input()) }
    }
}

extension [ProviderEvent] {
    fileprivate var compactionNotices: Int {
        filter {
            if case .notice(let notice) = $0 {
                notice.level == .info && notice.message == "native.assistant.onDevice.compacted"
            } else {
                false
            }
        }.count
    }
}
