// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Foundation
import MCPKit
import MCVectorCore
import Testing

@testable import MCVectorAssistant

extension MCVectorToolsTests {
    @Test func searchPluginsMergesSourcesAndKeepsGoingWhenOneFails() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.searchPages[.modrinth] = [pluginRecord(project: .modrinth(projectId: "abc"), name: "HomesPlus")]
            $0.searchPages[.spiget] = [pluginRecord(project: .spiget(resourceId: 77), name: "OldHomes")]
            $0.failingSources = [.hangar]
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let result = try await call(tools, "search_plugins", .object(["query": .string("homes")]))
        #expect(!result.isError)
        #expect(result.text.contains("[modrinth:abc]"))
        #expect(result.text.contains("[spigot:77]"))
        #expect(result.text.contains("Some sources failed"))
        #expect(result.structuredContent?["results"]?.arrayValue?.count == 2)
        let inputs = backend.withState { $0.searchInputs }
        #expect(inputs.count == 3)
        #expect(inputs.allSatisfy { $0.gameVersion == "1.21.4" && $0.software == "Paper" && $0.limit == 5 })
    }

    @Test func searchPluginsHonoursTheSourceArgumentAndExplainsUnsupportedServers() async throws {
        let backend = FakeBackend()
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let single = try await call(
            tools, "search_plugins", .object(["query": .string("x"), "source": .string("hangar")]))
        #expect(single.text == "No plugins matched \"x\".")
        #expect(backend.withState { $0.searchInputs.map(\.limit) } == [10])
        #expect(
            try await call(tools, "search_plugins", .object(["query": .string("x"), "source": .string("nope")])).isError
        )

        backend.withState { $0.profile.software = "Vanilla" }
        #expect(try await call(tools, "search_plugins", .object(["query": .string("x")])).isError)
    }

    @Test func allSourcesFailingIsAToolError() async throws {
        let backend = FakeBackend()
        backend.withState { $0.failingSources = [.modrinth, .hangar, .spiget] }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let result = try await call(tools, "search_plugins", .object(["query": .string("x")]))
        #expect(result.isError)
        #expect(result.text.hasPrefix("Search failed."))
    }

    @Test func listPluginsDescribesInstalledFiles() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.installed = [
                InstalledPlugin(
                    fileName: "Essentials.jar", enabled: true,
                    origin: PluginOrigin(project: .modrinth(projectId: "abc"), version: "2.21"), update: .unknown),
                InstalledPlugin(fileName: "Mine.jar.disabled", enabled: false, origin: nil, update: .local),
            ]
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let result = try await call(tools, "list_plugins")
        #expect(result.text.contains("- Essentials.jar (enabled) from Modrinth, version 2.21"))
        #expect(result.text.contains("- Mine.jar.disabled (disabled)"))
        #expect(result.structuredContent?["plugins"]?[0]?["id"]?.stringValue == "modrinth:abc")
    }

    @Test func installPluginConfirmsDependenciesAndReportsTheFiles() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.prepared = installPreview(
                artifacts: [
                    artifact(id: "abc", title: "HomesPlus", version: "1.4", fileName: "HomesPlus-1.4.jar"),
                    artifact(id: "dep", title: "Vault", version: "1.7", fileName: "Vault.jar", dependency: true),
                ],
                missing: ["dep"]
            )
            $0.executeResult = PluginInstallResult(
                serverId: "srv", installedFileNames: ["HomesPlus-1.4.jar", "Vault.jar"])
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let result = try await call(
            tools, "install_plugin", .object(["id": .string("modrinth:abc"), "version": .string("v1.4")]))
        #expect(!result.isError)
        #expect(result.text.contains("Installed HomesPlus 1.4 as plugins/HomesPlus-1.4.jar, plugins/Vault.jar"))
        #expect(result.structuredContent?["restartRequired"]?.boolValue == true)
        let executed = backend.withState { $0.executed }
        #expect(executed.count == 1)
        #expect(executed[0].0 == "token")
        #expect(executed[0].1 == ["dep"])
    }

    @Test func installPluginRefusesWhatTheCoreRefusesAndWrongVersions() async throws {
        let backend = FakeBackend()
        let main = artifact(id: "abc", title: "HomesPlus", version: "1.4", fileName: "H.jar")
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        let cases: [(PluginInstallPolicy, String?)] = [
            (.externalDownload, "https://example.test/download"), (.incompletePreview, nil), (.incompatible, nil),
            (.unverifiedBlocked, nil),
        ]
        for (policy, external) in cases {
            backend.withState { $0.prepared = installPreview(policy: policy, artifacts: [main], externalUrl: external) }
            let result = try await call(tools, "install_plugin", .object(["id": .string("modrinth:abc")]))
            #expect(result.isError, "\(policy)")
        }
        backend.withState { $0.prepared = installPreview(artifacts: [main]) }
        let wrong = try await call(
            tools, "install_plugin", .object(["id": .string("modrinth:abc"), "version": .string("1.3")]))
        #expect(!wrong.isError)
        #expect(backend.withState { $0.preparedVersionIDs.last! } == "1.3")
        #expect(wrong.text.contains("1.4"))
        #expect(backend.withState { !$0.executed.isEmpty })
        #expect(try await call(tools, "install_plugin", .object(["id": .string("abc")])).isError)
    }

    @Test func removePluginChecksTheInstalledList() async throws {
        let backend = FakeBackend()
        backend.withState {
            $0.installed = [InstalledPlugin(fileName: "Essentials.jar", enabled: true, origin: nil, update: .local)]
        }
        let tools = MCVectorTools.tools(context: makeContext(backend: backend))
        #expect(try await call(tools, "remove_plugin", .object(["file_name": .string("Other.jar")])).isError)
        #expect(try await call(tools, "remove_plugin", .object(["file_name": .string("../Essentials.jar")])).isError)
        #expect(backend.withState { $0.uninstalled.isEmpty })
        let result = try await call(tools, "remove_plugin", .object(["file_name": .string("Essentials.jar")]))
        #expect(!result.isError)
        #expect(backend.withState { $0.uninstalled } == ["Essentials.jar"])
    }

    /// The approval card's "Back up the server first" covers plugin changes too.
    @Test(arguments: [
        ("install_plugin", ["id": MCPValue.string("modrinth:abc")]),
        ("remove_plugin", ["file_name": MCPValue.string("Essentials.jar")]),
    ])
    func aPluginChangeBacksUpFirstWhenTheCardSaysSo(name: String, arguments: [String: MCPValue]) async throws {
        func run(_ choices: ApprovalChoices?, backupFails: Bool = false) async throws -> (FakeBackend, MCPToolResult) {
            let backend = FakeBackend()
            backend.withState {
                $0.installed = [InstalledPlugin(fileName: "Essentials.jar", enabled: true, origin: nil, update: .local)]
                $0.prepared = installPreview(artifacts: [])
                $0.managementFailures = backupFails ? ["create_backup"] : []
            }
            let context = makeContext(backend: backend)
            let raw = MCPValue.object(arguments)
            if let choices {
                await context.choices.record(toolName: name, arguments: jsonValue(raw), choices: choices)
            }
            return (backend, try await call(MCVectorTools.tools(context: context), name, raw))
        }

        let (ticked, tickedResult) = try await run(ApprovalChoices(backupFirst: true))
        #expect(!tickedResult.isError, "\(tickedResult.text)")
        #expect(ticked.withState { $0.managementCalls } == ["create_backup"])

        for choices in [ApprovalChoices(backupFirst: false), nil] {
            let (backend, result) = try await run(choices)
            #expect(!result.isError, "\(result.text)")
            #expect(backend.withState { $0.managementCalls.isEmpty })
        }

        // A failed backup leaves the plugins alone.
        let (failed, failure) = try await run(ApprovalChoices(backupFirst: true), backupFails: true)
        #expect(failure.isError)
        #expect(failed.withState { $0.executed.isEmpty && $0.uninstalled.isEmpty })
    }
}
