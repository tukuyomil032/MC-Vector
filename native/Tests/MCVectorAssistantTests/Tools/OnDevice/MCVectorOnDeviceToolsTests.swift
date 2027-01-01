// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCPKit
import Synchronization
import Testing

@testable import AIAssistantCore
@testable import MCVectorAssistant

@MainActor
struct MCVectorOnDeviceToolsTests {
    private func context() -> MCVectorToolContext {
        MCVectorToolContext(
            binding: ServerBinding(serverID: "srv", control: FakeServerControl()),
            backend: FakeBackend(), plugins: PluginRecordCache(), onServerCreated: { _ in })
    }

    @Test func catalogHasTheNineNamesMutabilityFlagsAndExistingHandlers() {
        let definitions = MCVectorOnDeviceToolCatalog.definitions
        #expect(
            definitions.map(\.name) == [
                "get_server_status", "read_recent_logs", "list_players", "list_plugins", "list_backups",
                "start_server", "stop_server", "restart_server", "create_backup",
            ])
        #expect(definitions.map(\.mutates) == [false, false, false, false, false, true, true, true, true])

        let handlers = Set(MCVectorTools.tools(context: context()).map(\.name))
        #expect(definitions.allSatisfy { handlers.contains($0.name) })
        #expect(MCVectorOnDeviceToolCatalog.totalCharacterCount == 524)
    }

    @Test func argumentValuesMatchTheMCPHandlerSchemas() {
        #expect(MCVectorOnDeviceToolArguments.recentLogs(lines: 12) == .object(["lines": .int(12)]))
        #expect(MCVectorOnDeviceToolArguments.recentLogs(lines: 100) == .object(["lines": .int(40)]))
        #expect(MCVectorOnDeviceToolArguments.createBackup(name: "nightly") == .object(["name": .string("nightly")]))
        // Like the CLIs: no name means no key, so the approval card's preview can be built.
        #expect(MCVectorOnDeviceToolArguments.createBackup(name: nil) == .object([:]))
        #expect(MCVectorOnDeviceToolArguments.createBackup(name: "  ") == .object([:]))
    }

    @Test func resultTextPreservesErrorsAndTruncatesRecentLogs() {
        #expect(
            mcVectorOnDeviceToolText(MCPToolResult(text: "bad", isError: true), toolName: "list_players")
                == "Error: bad")

        let lines = (1...60).map(String.init).joined(separator: "\n")
        let recent = mcVectorOnDeviceToolText(MCPToolResult(text: lines), toolName: "read_recent_logs")
        #expect(recent.split(separator: "\n").count == 40)
        #expect(recent.hasPrefix("21\n"))
        #expect(recent.count <= 2_000)

        let longLine = String(repeating: "x", count: 2_100)
        #expect(mcVectorOnDeviceToolText(MCPToolResult(text: longLine), toolName: "read_recent_logs").count == 2_000)
    }

    @Test func declinedHostNeverRunsTheHandlerBody() async throws {
        let called = Mutex(false)
        let holder = OnDeviceHostHolder()
        let host = OnDeviceToolHost(
            policy: AssistantToolPolicy(permissions: ["start_server": .approve]),
            emit: { event in
                if case .approval(let request) = event {
                    Task { @MainActor in holder.host?.resolveApproval(request.id, optionID: "decline") }
                }
            })
        holder.host = host
        host.beginTurn()

        let result = try await host.run(name: "start_server", arguments: .object([:]), mutates: true) {
            called.withLock { $0 = true }
            return "started"
        }

        #expect(result == "The user declined start_server.")
        #expect(!called.withLock { $0 })
        host.endTurn()
    }

    #if canImport(FoundationModels)
        @Test func foundationModelsToolListMatchesCatalog() async throws {
            guard #available(macOS 26, *) else { return }
            let host = OnDeviceToolHost(policy: AssistantToolPolicy(), emit: { _ in })
            let tools = MCVectorOnDeviceTools(context: context()).tools(host: host, readingOnly: false)
            #expect(tools.count == 9)
            #expect(Set(tools.map(\.name)) == Set(MCVectorOnDeviceToolCatalog.definitions.map(\.name)))

            let reading = MCVectorOnDeviceTools(context: context()).tools(host: host, readingOnly: true)
            #expect(
                reading.map(\.name) == [
                    "get_server_status", "read_recent_logs", "list_players", "list_plugins", "list_backups",
                ])
        }
    #endif
}

@MainActor
private final class OnDeviceHostHolder {
    var host: OnDeviceToolHost?
}
