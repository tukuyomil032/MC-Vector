// SPDX-License-Identifier: AGPL-3.0-only
import Testing

@testable import AIAssistantCore

@MainActor
struct OnDeviceToolsTests {
    /// Like the CLIs' cards: no arguments, no block under the card.
    @Test func theCardShowsArgumentsOnlyWhenThereAreAny() {
        #expect(OnDeviceToolHost.cardDetail(.object([:])) == nil)
        #expect(OnDeviceToolHost.cardDetail(.object(["name": .string("nightly")]))?.contains("nightly") == true)
    }

    @Test(arguments: [ToolPermission.auto, .approve, .alwaysConfirm, .forbidden])
    func permissionAndTimeline(permission: ToolPermission) async throws {
        let (stream, events) = AsyncStream<ProviderEvent>.makeStream()
        let host = OnDeviceToolHost(policy: AssistantToolPolicy(permissions: ["start_server": permission])) {
            events.yield($0)
        }
        host.beginTurn()
        let arguments = JSONValue.object(["server": .string("example")])
        let call = Task {
            await host.run(name: "mcp__mcvector__start_server", arguments: arguments, mutates: true) { "Started" }
        }
        var iterator = stream.makeAsyncIterator()
        guard case .toolStarted(let toolID, let tool) = await iterator.next() else {
            Issue.record("Missing tool call")
            host.endTurn()
            return
        }
        #expect(tool.title == "start_server")
        #expect(tool.detail?.contains("example") == true)
        if permission == .approve || permission == .alwaysConfirm {
            guard case .approval(let request) = await iterator.next() else {
                Issue.record("Missing approval")
                host.endTurn()
                return
            }
            #expect(request.kind == .tool)
            #expect(request.toolName == "start_server")
            #expect(request.toolInput == arguments)
            #expect(request.toolItemID == toolID)
            host.resolveApproval(request.id, optionID: "approve")
            guard case .requestResolved = await iterator.next() else {
                Issue.record("Missing approval resolution")
                return
            }
        }
        let expected = permission == .forbidden ? "Permission denied for start_server." : "Started"
        #expect(await call.value == expected)
        guard case .toolOutput(let outputID, let output) = await iterator.next(),
            case .toolUpdated(let updateID, let update) = await iterator.next()
        else {
            Issue.record("Missing tool result")
            return
        }
        #expect(outputID == toolID && updateID == toolID)
        #expect(output == expected)
        #expect(update.status == (permission == .forbidden ? .declined : .completed))
        #expect(host.ranTool == (permission != .forbidden))
    }

    @Test(arguments: [false, true])
    func declineOrInterruptWhileWaiting(interrupted: Bool) async {
        let (requests, continuation) = AsyncStream<ApprovalRequest>.makeStream()
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) {
            if case .approval(let request) = $0 { continuation.yield(request) }
        }
        host.beginTurn()
        let call = Task {
            await host.run(name: "start_server", arguments: .null, mutates: true) {
                Issue.record("Declined body ran")
                return ""
            }
        }
        var iterator = requests.makeAsyncIterator()
        guard let request = await iterator.next() else { return }
        if interrupted { host.endTurn() } else { host.resolveApproval(request.id, optionID: "decline") }
        #expect(await call.value == "The user declined start_server.")
        #expect(!host.ranTool)
    }

    @Test func capsCallsPerTurnAndResetsOnNextTurn() async {
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) { _ in }
        host.beginTurn()
        #expect(
            await host.run(name: "unknown", arguments: .null, mutates: false) { "" }
                == "Permission denied for unknown.")
        for _ in 0..<2 {
            #expect(
                await host.run(name: "get_server_status", arguments: .null, mutates: false) { "Online" } == "Online")
        }
        #expect(
            await host.run(name: "get_server_status", arguments: .null, mutates: false) { "" }
                == "Tool limit reached for this turn.")
        host.endTurn()
        host.beginTurn()
        #expect(await host.run(name: "get_server_status", arguments: .null, mutates: false) { "Online" } == "Online")
    }

    @Test func mutationBodiesAreSerialized() async {
        let (starts, start) = AsyncStream<String>.makeStream()
        let (entered, enter) = AsyncStream<Void>.makeStream()
        let (release, permit) = AsyncStream<Void>.makeStream()
        let host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["start_server": .auto, "stop_server": .auto])
        ) { if case .toolStarted(_, let tool) = $0 { start.yield(tool.title) } }
        host.beginTurn()
        let state = MutationState()
        let first = Task {
            await host.run(name: "start_server", arguments: .null, mutates: true) {
                enter.yield(())
                for await _ in release { break }
                await state.releaseFirst()
                return "First"
            }
        }
        var firstEntry = entered.makeAsyncIterator()
        _ = await firstEntry.next()
        let second = Task {
            await host.run(name: "stop_server", arguments: .null, mutates: true) {
                await state.checkRelease()
                return "Second"
            }
        }
        var calls = starts.makeAsyncIterator()
        #expect(await calls.next() == "start_server")
        #expect(await calls.next() == "stop_server")
        permit.yield(())
        #expect(await first.value == "First")
        #expect(await second.value == "Second")
    }
}

private actor MutationState {
    private var released = false

    func releaseFirst() { released = true }

    func checkRelease() {
        #expect(released)
    }
}
