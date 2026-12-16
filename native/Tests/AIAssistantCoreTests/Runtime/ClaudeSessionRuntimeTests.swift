// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor
struct ClaudeSessionRuntimeTests {
    private static let streamedToolTurn = """
        [
          {
            "type": "stream_event",
            "event": { "type": "message_start", "message": { "id": "msg-first" } }
          },
          {
            "type": "stream_event",
            "event": { "type": "content_block_start", "index": 0, "content_block": { "type": "text" } }
          },
          {
            "type": "stream_event",
            "event": {
              "type": "content_block_delta", "index": 0,
              "delta": { "type": "text_delta", "text": "The official plugin is compatible." }
            }
          },
          {
            "type": "stream_event",
            "event": {
              "type": "content_block_start", "index": 1,
              "content_block": { "type": "tool_use", "id": "tool-1", "name": "install_plugin" }
            }
          },
          {
            "type": "assistant",
            "message": {
              "id": "msg-first",
              "content": [
                { "type": "text", "text": "The official plugin is compatible." },
                { "type": "tool_use", "id": "tool-1", "name": "install_plugin", "input": {} }
              ]
            }
          },
          {
            "type": "stream_event",
            "event": { "type": "message_stop" }
          },
          {
            "type": "user",
            "message": {
              "content": [ { "type": "tool_result", "tool_use_id": "tool-1", "content": "Installed." } ]
            }
          },
          {
            "type": "stream_event",
            "event": { "type": "message_start", "message": { "id": "msg-final" } }
          },
          {
            "type": "stream_event",
            "event": { "type": "content_block_start", "index": 0, "content_block": { "type": "text" } }
          },
          {
            "type": "stream_event",
            "event": {
              "type": "content_block_delta", "index": 0,
              "delta": { "type": "text_delta", "text": "Installation completed." }
            }
          },
          {
            "type": "assistant",
            "message": {
              "id": "msg-final",
              "content": [ { "type": "text", "text": "Installation completed." } ]
            }
          },
          {
            "type": "stream_event",
            "event": { "type": "message_stop" }
          },
          {
            "type": "stream_event",
            "event": { "type": "content_block_start", "index": 1, "content_block": { "type": "text" } }
          },
          {
            "type": "stream_event",
            "event": {
              "type": "content_block_delta", "index": 1,
              "delta": { "type": "text_delta", "text": "Installation completed." }
            }
          },
          {
            "type": "result", "subtype": "success", "is_error": false,
            "result": "The official plugin is compatible. Installation completed."
          }
        ]
        """

    private func runtime() async throws -> (AssistantModel, ChatRuntime) {
        let model = AssistantModel(persistenceEnabled: false)
        let thread = try #require(model.newThread(provider: .claude))
        let runtime = ChatRuntime(threadID: thread.id, app: model, persistenceEnabled: false)
        await runtime.ensureLoaded()
        runtime.cancelPersistence()
        return (model, runtime)
    }

    private func session() -> ClaudeSession {
        ClaudeSession(
            configuration: SessionConfiguration(
                provider: .claude,
                executable: URL(fileURLWithPath: "/lab/claude"),
                workingDirectory: URL(fileURLWithPath: "/lab"),
                environment: [:],
                runtimeMode: .supervised,
                interactionMode: .build
            ))
    }

    private func assistantTexts(in runtime: ChatRuntime) -> [String] {
        runtime.entries.compactMap { entry in
            guard case .assistant(let message) = entry.item.content else { return nil }
            return message.text
        }
    }

    private func feed(_ json: String, to session: ClaudeSession) throws {
        for line in try #require(JSONValue.parse(json)?.array) {
            session.handle(line)
        }
    }

    @Test func streamedRepliesAroundToolCallAppearOnce() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let session = session()
        session.onEvent = { runtime.handle($0) }

        try feed(Self.streamedToolTurn, to: session)

        #expect(
            assistantTexts(in: runtime) == ["The official plugin is compatible.", "Installation completed."])
    }

    @Test func resultOnlyReplyAppearsOnce() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let session = session()
        session.onEvent = { runtime.handle($0) }
        let result = """
            { "type": "result", "subtype": "success", "is_error": false, "result": "Reply from result." }
            """

        try feed("[\(result)]", to: session)

        #expect(assistantTexts(in: runtime) == ["Reply from result."])
    }
}
