// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Ported Core tests to the native module and added shared approval-choice resolution coverage. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

@MainActor
struct ChatRuntimeTests {
    private func runtime(previewProvider: (any ApprovalPreviewProvider)? = nil) async throws -> (
        AssistantModel, ChatRuntime
    ) {
        let model = AssistantModel(persistenceEnabled: false, previewProvider: previewProvider)
        let thread = try #require(model.newThread(provider: .claude))
        let runtime = ChatRuntime(threadID: thread.id, app: model, persistenceEnabled: false)
        await runtime.ensureLoaded()
        runtime.cancelPersistence()
        return (model, runtime)
    }
    private func waitForPreview(_ id: String, in runtime: ChatRuntime) async -> ApprovalPreview? {
        for _ in 0..<100 {
            if let preview = runtime.previews[id] { return preview }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
    @Test func followUpQueueReordersAndBundlesWithoutLosingMessages() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        runtime.enqueueFollowUp(text: "first", attachments: [])
        runtime.enqueueFollowUp(text: "second", attachments: [])
        runtime.enqueueFollowUp(text: "third", attachments: [])
        let ids = runtime.followUps.map(\.id)
        #expect(runtime.moveFollowUp(ids[2], to: ids[0], placeAfter: false))
        #expect(runtime.followUps.map(\.text) == ["third", "first", "second"])
        runtime.bundleFollowUp(ids[1], onto: ids[0])
        #expect(runtime.followUps[1].bundleID == runtime.followUps[2].bundleID)
        runtime.unbundleFollowUp(ids[1])
        #expect(runtime.followUps.allSatisfy { $0.bundleID == nil })
        runtime.removeFollowUp(ids[0])
        #expect(runtime.followUps.map(\.text) == ["third", "second"])
    }
    @Test func approvalCreatesPreviewAndResolutionRemovesBoth() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let option = ApprovalRequest.Option(id: "allow", title: "Allow", role: .approve)
        let request = ApprovalRequest(
            id: "request", kind: .tool, title: "Write server properties", options: [option],
            toolName: "mcp__server__update_server_properties",
            toolInput: .object([
                "path": .string("server.properties"), "before": .string("pvp=true"), "after": .string("pvp=false"),
                "summary": .string("Disable PvP"),
            ]))
        runtime.handle(.approval(request))
        #expect(runtime.approvals.map(\.id) == ["request"])
        let preview = await waitForPreview("request", in: runtime)
        #expect(preview != nil)
        let change = try #require(runtime.proposedChanges.first)
        #expect(change.path == "server.properties")
        #expect(change.before == "pvp=true")
        #expect(change.after == "pvp=false")
        #expect(change.requestID == "request")
        runtime.resolve(request, option: option)
        #expect(runtime.approvals.isEmpty)
        #expect(runtime.proposedChanges.isEmpty)
        #expect(runtime.previews["request"] == nil)
    }

    @Test func resolveApprovalRecordsChoicesBeforeRemovingTheRequest() async throws {
        let (model, runtime) = try await runtime()
        let input: JSONValue = .object([
            "id": .string("modrinth:essentialsx"),
            "filters": .object(["loader": .string("paper"), "gameVersion": .string("1.21.4")]),
        ])
        let options = [
            ApprovalRequest.Option(id: "allow", title: "Allow", role: .approve),
            ApprovalRequest.Option(id: "deny", title: "Decline", role: .decline),
        ]
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "install", kind: .tool, title: "Install plugin", options: options,
                    toolName: "mcp__mcvector__install_plugin", toolInput: input
                )))

        await runtime.resolveApproval(
            requestID: "install",
            optionID: "allow",
            choices: ApprovalChoices(backupFirst: true, pluginVersionID: "version-id")
        )

        let reordered: JSONValue = .object([
            "filters": .object(["gameVersion": .string("1.21.4"), "loader": .string("paper")]),
            "id": .string("modrinth:essentialsx"),
        ])
        #expect(
            await model.approvalChoiceStore.take(toolName: "install_plugin", arguments: reordered)
                == ApprovalChoices(
                    backupFirst: true, pluginVersionID: "version-id"
                ))
        #expect(runtime.approvals.isEmpty)
    }

    @Test func decliningApprovalDoesNotStoreChoices() async throws {
        let (model, runtime) = try await runtime()
        let input: JSONValue = .object(["path": .string("plugins/example.jar")])
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "remove", kind: .tool, title: "Remove plugin",
                    options: [
                        .init(id: "allow", title: "Allow", role: .approve),
                        .init(id: "deny", title: "Decline", role: .decline),
                    ],
                    toolName: "mcp__mcvector__remove_plugin", toolInput: input
                )))

        await runtime.resolveApproval(
            requestID: "remove", optionID: "deny", choices: ApprovalChoices(backupFirst: true))

        #expect(await model.approvalChoiceStore.take(toolName: "remove_plugin", arguments: input) == nil)
    }

    @Test func updatePropertiesPreviewDefaultsMissingPath() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let input: JSONValue = .object(["before": .string("pvp=true"), "after": .string("pvp=false")])
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "default-path", kind: .tool, title: "Update server properties", options: [],
                    toolName: "mcp__mcvector__update_server_properties", toolInput: input)))
        let preview = await waitForPreview("default-path", in: runtime)
        #expect(preview != nil)
        #expect(runtime.proposedChanges.first?.path == "server.properties")
    }

    @Test func richApprovalPreviewIsKeyedAndRemovedWhenResolved() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let preview: JSONValue = .object([
            "kind": .string("plugin"), "action": .string("install"), "name": .string("EssentialsX"),
            "version": .string("2.21.0"), "source": .string("Modrinth"),
            "projectURL": .string("https://modrinth.com/plugin/essentialsx"),
            "downloadURL": .string("https://cdn.modrinth.com/data/hXiIvTyT/versions/SKQwLLoQ/EssentialsX-2.21.0.jar"),
            "destination": .string("plugins/EssentialsX-2.21.0.jar"),
            "gameVersions": .array([.string("1.21.1")]), "description": .string("Homes and warps."),
            "iconURL": .string("https://cdn.modrinth.com/data/hXiIvTyT/166d29c94a97092b4fd65df498a55b59de5ab0c9.png"),
            "downloads": .int(974_493),
            "dependencies": .array([]),
        ])
        let option = ApprovalRequest.Option(id: "allow", title: "Allow", role: .approve)
        let request = ApprovalRequest(
            id: "plugin-approval", kind: .tool, title: "Install EssentialsX", options: [option],
            toolName: "mcp__mcvector__install_plugin", toolInput: .object(["preview": preview]))
        runtime.handle(.approval(request))
        _ = await waitForPreview(request.id, in: runtime)
        guard case .plugin(let plugin)? = runtime.previews[request.id] else {
            Issue.record("Expected a typed plugin preview")
            return
        }
        #expect(plugin.destination == "plugins/EssentialsX-2.21.0.jar")
        #expect(runtime.proposedChanges.isEmpty)
        runtime.resolve(request, option: option)
        #expect(runtime.previews[request.id] == nil)
    }

    @Test func unrelatedOrEscapingToolInputDoesNotCreatePreview() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let input: JSONValue = .object(["path": .string("../secret"), "before": .string("a"), "after": .string("b")])
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "unsafe", kind: .tool, title: "Write", options: [], toolName: "write_config_file",
                    toolInput: input)))
        #expect(runtime.proposedChanges.isEmpty)
    }

    @Test func readAndForbiddenToolsResolveWithoutApprovalCards() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "read-tool", kind: .tool, title: "Read properties",
                    options: [
                        .init(id: "allow", title: "Approve", role: .approve),
                        .init(id: "deny", title: "Decline", role: .decline),
                    ],
                    toolName: "mcp__mcvector__get_server_properties", toolInput: .object([:])
                )))
        runtime.handle(
            .approval(
                ApprovalRequest(
                    id: "forbidden-tool", kind: .tool, title: "Unknown tool",
                    options: [
                        .init(id: "allow", title: "Approve", role: .approve),
                        .init(id: "deny", title: "Decline", role: .decline),
                    ],
                    toolName: "mcp__mcvector__unlisted_tool", toolInput: .object([:])
                )))
        #expect(runtime.approvals.isEmpty)
        #expect(runtime.previews.isEmpty)
    }

    @Test func alwaysConfirmRemovesSessionApprovalOption() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        let request = ApprovalRequest(
            id: "dangerous-tool", kind: .tool, title: "Remove plugin",
            options: [
                .init(id: "allow", title: "Approve", role: .approve),
                .init(id: "always", title: "Approve for session", role: .approveAlways),
                .init(id: "deny", title: "Decline", role: .decline),
            ],
            toolName: "mcp__mcvector__remove_plugin", toolInput: .object([:])
        )
        runtime.handle(.approval(request))
        #expect(runtime.approvals.first?.options.map(\.role) == [.approve, .decline])
    }

    @Test func approvalPreviewProviderGetsBareNameAndOverridesInputFallback() async throws {
        let (model, runtime) = try await runtime(previewProvider: FixedPreviewProvider())
        _ = model
        let request = ApprovalRequest(
            id: "provider-preview", kind: .tool, title: "Write config",
            options: [.init(id: "allow", title: "Approve", role: .approve)],
            toolName: "mcp__mcvector__write_config_file",
            toolInput: .object([
                "path": .string("plugins/config.yml"),
                "preview": .object(["kind": .string("command"), "command": .string("fallback")]),
            ])
        )
        runtime.handle(.approval(request))
        _ = await waitForPreview(request.id, in: runtime)
        guard case .fileChange(let change)? = runtime.previews[request.id] else {
            Issue.record("Expected the provider preview to take precedence")
            return
        }
        #expect(change.path == "plugins/config.yml")
        #expect(change.after == "new")
    }
    @Test func anApprovalWaitsForThePreviewThatIsStillBeingPrepared() async throws {
        let provider = SlowPreviewProvider()
        let (model, runtime) = try await runtime(previewProvider: provider)
        _ = model
        let approve = ApprovalRequest.Option(id: "allow", title: "Approve", role: .approve)
        let request = ApprovalRequest(
            id: "slow-preview", kind: .tool, title: "Upgrade", options: [approve],
            toolName: "mcp__mcvector__upgrade_server", toolInput: .object([:]))
        runtime.handle(.approval(request))
        runtime.resolve(request, option: approve)
        // Still waiting: the preview (where an upgrade's plan is made) has not finished.
        #expect(runtime.approvals.contains { $0.id == request.id })
        for _ in 0..<100 where runtime.approvals.contains(where: { $0.id == request.id }) {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(await provider.finished)
        #expect(runtime.approvals.isEmpty)
    }
    @Test func deltasAreFlushedBeforeCompletionAndToolUpdates() async throws {
        let (model, runtime) = try await runtime()
        _ = model
        runtime.handle(.messageDelta(id: "reply", text: "Hello "))
        runtime.handle(.messageDelta(id: "reply", text: "server"))
        runtime.handle(.messageCompleted(id: "reply", text: ""))
        let entry = try #require(runtime.entries.first { $0.id == "reply" })
        guard case .assistant(let message) = entry.item.content else {
            Issue.record("Expected assistant row")
            return
        }
        #expect(message.text == "Hello server")
        #expect(!message.isStreaming)
    }

}

private actor SlowPreviewProvider: ApprovalPreviewProvider {
    private(set) var finished = false
    func preview(toolName: String, arguments: JSONValue) async -> ApprovalPreview? {
        try? await Task.sleep(for: .milliseconds(300))
        finished = true
        return nil
    }
}

private struct FixedPreviewProvider: ApprovalPreviewProvider {
    func preview(toolName: String, arguments: JSONValue) async -> ApprovalPreview? {
        guard toolName == "write_config_file", arguments["path"]?.string == "plugins/config.yml" else { return nil }
        return .fileChange(
            PreviewFileChange(path: "plugins/config.yml", before: "old", after: "new", summary: "Update config"))
    }
}
