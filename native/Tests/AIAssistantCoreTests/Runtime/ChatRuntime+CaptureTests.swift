// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): added; covers the capture tooling's approval entry point. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

/// `requestApprovalForCapture` asks the way Claude Code asks for an MCP tool, through the live path.
@MainActor
struct ChatRuntimeCaptureTests {
    private func runtime() async throws -> (AssistantModel, ChatRuntime) {
        let model = AssistantModel(persistenceEnabled: false)
        let thread = try #require(model.newThread(provider: .claude))
        let runtime = ChatRuntime(threadID: thread.id, app: model, persistenceEnabled: false)
        await runtime.ensureLoaded()
        runtime.cancelPersistence()
        return (model, runtime)
    }

    @Test func theRequestLooksLikeClaudeCodesMCPApproval() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let input: JSONValue = ["path": "server.properties", "changes": ["motd": "Hello"]]
        runtime.requestApprovalForCapture(
            id: "capture", toolName: "mcp__mcvector__update_server_properties", input: input)

        let request = try #require(runtime.approvals.first)
        #expect(request.id == "capture")
        #expect(request.kind == .tool)
        #expect(request.title == "mcp__mcvector__update_server_properties")
        #expect(request.detail == "server.properties")
        #expect(request.options.map(\.title) == ["Approve", "Decline"])
        #expect(request.toolInput == input)
    }

    @Test func anAutomaticToolIsNotShown() async throws {
        let (model, runtime) = try await runtime()
        model.toolPolicy = AssistantToolPolicy(mcpServers: [], permissions: ["get_server_status": .auto])
        runtime.requestApprovalForCapture(id: "auto", toolName: "mcp__mcvector__get_server_status", input: [:])
        #expect(runtime.approvals.isEmpty)
    }
}
