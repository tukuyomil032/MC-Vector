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
            try await host.run(name: "mcp__mcvector__start_server", arguments: arguments, mutates: true) { "Started" }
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
        #expect(try await call.value == expected)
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
    func declineOrInterruptWhileWaiting(interrupted: Bool) async throws {
        let (requests, continuation) = AsyncStream<ApprovalRequest>.makeStream()
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) {
            if case .approval(let request) = $0 { continuation.yield(request) }
        }
        host.beginTurn()
        let call = Task {
            try await host.run(name: "start_server", arguments: .null, mutates: true) {
                Issue.record("Declined body ran")
                return ""
            }
        }
        var iterator = requests.makeAsyncIterator()
        guard let request = await iterator.next() else { return }
        if interrupted { host.endTurn() } else { host.resolveApproval(request.id, optionID: "decline") }
        #expect(try await call.value == "The user declined start_server.")
        #expect(!host.ranTool)
    }

    /// Asked whether the server runs, the small model went on to stop it.
    @Test(arguments: [ToolPermission.auto, .approve])
    func aQuestionNeverChangesTheServer(permission: ToolPermission) async throws {
        var events = 0
        var judged: [String] = []
        var host: OnDeviceToolHost!
        host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["stop_server": permission]),
            onlyAsks: {
                judged.append($0)
                return true
            },
            emit: {
                events += 1
                // A card that should not be there must fail the test, not hold it up.
                if case .approval(let card) = $0 {
                    Task { @MainActor in host.resolveApproval(card.id, optionID: "decline") }
                }
            })
        host.beginTurn(request: "Is the server running?")
        for _ in 0..<2 {
            await #expect(throws: OnDeviceGenerationError.onlyAsked) {
                try await host.run(name: "stop_server", arguments: .null, mutates: true) {
                    Issue.record("The server was changed")
                    return ""
                }
            }
        }
        #expect(events == 0, "Nothing is shown for a call the user did not ask for")
        #expect(judged == ["Is the server running?"], "One turn is judged once")
        #expect(!host.ranTool)
    }

    @Test func aRequestAndAReadingGoThrough() async throws {
        var judged: [String] = []
        let host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["stop_server": .auto]),
            onlyAsks: {
                judged.append($0)
                return $0 == "Is it running?"
            },
            emit: { _ in })
        host.beginTurn(request: "Is it running?")
        #expect(
            try await host.run(name: "get_server_status", arguments: .null, mutates: false) { "Online" } == "Online")
        #expect(judged.isEmpty, "Reading needs no judgement")
        host.endTurn()
        host.beginTurn(request: "Stop it")
        #expect(try await host.run(name: "stop_server", arguments: .null, mutates: true) { "Stopped" } == "Stopped")
        #expect(judged == ["Stop it"])
    }

    @Test func answeringAgainReadsNothingTwice() async throws {
        var shown = 0
        var read = 0
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) { if case .toolStarted = $0 { shown += 1 } }
        func status(_ lines: Int = 1) async throws -> String {
            try await host.run(
                name: "read_recent_logs", arguments: .object(["lines": .int(lines)]), mutates: false
            ) {
                await MainActor.run { read += 1 }
                return "Log \(lines)"
            }
        }
        host.beginTurn()
        #expect(try await status() == "Log 1")
        host.answerAgain()
        #expect(try await status() == "Log 1")
        #expect(shown == 1 && read == 1, "The card is not shown a second time")
        #expect(try await status(2) == "Log 2", "Other arguments are another reading")
        #expect(try await status() == "Log 1")
        #expect(read == 3, "Asked once more, the server is read again")
    }

    /// "Restart it, then check": the second look must not be the first one's result.
    @Test func withinATurnEveryReadingIsFresh() async throws {
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) { _ in }
        host.beginTurn()
        for state in ["Stopped", "Running"] {
            let text = try await host.run(name: "get_server_status", arguments: .null, mutates: false) { state }
            #expect(text == state)
        }
    }

    @Test func aTurnThatEndsDuringTheJudgementChangesNothing() async throws {
        var host: OnDeviceToolHost!
        host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["stop_server": .auto]),
            onlyAsks: { _ in
                host.endTurn()
                return false
            },
            emit: { _ in })
        host.beginTurn(request: "Stop it")
        let result = try await host.run(name: "stop_server", arguments: .null, mutates: true) {
            Issue.record("The server was changed")
            return ""
        }
        #expect(result == "The user declined stop_server.")
    }

    @Test func capsCallsPerTurnAndResetsOnNextTurn() async throws {
        let host = OnDeviceToolHost(policy: AssistantToolPolicy()) { _ in }
        host.beginTurn()
        #expect(
            try await host.run(name: "unknown", arguments: .null, mutates: false) { "" }
                == "Permission denied for unknown.")
        for _ in 0..<2 {
            #expect(
                try await host.run(name: "get_server_status", arguments: .null, mutates: false) { "Online" } == "Online"
            )
        }
        #expect(
            try await host.run(name: "get_server_status", arguments: .null, mutates: false) { "" }
                == "Tool limit reached for this turn.")
        host.endTurn()
        host.beginTurn()
        #expect(
            try await host.run(name: "get_server_status", arguments: .null, mutates: false) { "Online" } == "Online")
    }

    @Test func mutationBodiesAreSerialized() async throws {
        let (starts, start) = AsyncStream<String>.makeStream()
        let (entered, enter) = AsyncStream<Void>.makeStream()
        let (release, permit) = AsyncStream<Void>.makeStream()
        let host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["start_server": .auto, "stop_server": .auto])
        ) { if case .toolStarted(_, let tool) = $0 { start.yield(tool.title) } }
        host.beginTurn()
        let state = MutationState()
        let first = Task {
            try await host.run(name: "start_server", arguments: .null, mutates: true) {
                enter.yield(())
                for await _ in release { break }
                await state.releaseFirst()
                return "First"
            }
        }
        var firstEntry = entered.makeAsyncIterator()
        _ = await firstEntry.next()
        let second = Task {
            try await host.run(name: "stop_server", arguments: .null, mutates: true) {
                await state.checkRelease()
                return "Second"
            }
        }
        var calls = starts.makeAsyncIterator()
        #expect(await calls.next() == "start_server")
        #expect(await calls.next() == "stop_server")
        permit.yield(())
        #expect(try await first.value == "First")
        #expect(try await second.value == "Second")
    }
}

private actor MutationState {
    private var released = false

    func releaseFirst() { released = true }

    func checkRelease() {
        #expect(released)
    }
}
