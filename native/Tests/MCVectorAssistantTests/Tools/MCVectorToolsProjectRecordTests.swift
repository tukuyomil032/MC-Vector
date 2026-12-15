// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import MCPKit
import MCVectorCore
import Testing

@testable import MCVectorAssistant

@MainActor
struct MCVectorToolsProjectRecordTests {
    @Test func installPluginUsesFetchedProjectNameWhenNoSearchRecordExists() async throws {
        let backend = FakeBackend()
        let project = PluginProject.modrinth(projectId: "abc")
        let cache = PluginRecordCache()
        backend.withState {
            $0.projectRecords["modrinth:abc"] = pluginRecord(
                project: project, name: "LuckPerms", summary: "Permissions management.")
            $0.prepared = installPreview(
                artifacts: [
                    artifact(id: "abc", title: "v5.5.95-bukkit", version: "5.5.95", fileName: "LuckPerms.jar")
                ])
            $0.executeResult = PluginInstallResult(serverId: "srv", installedFileNames: ["LuckPerms.jar"])
        }
        let context = MCVectorToolContext(
            binding: ServerBinding(serverID: "srv", control: nil), backend: backend, plugins: cache,
            onServerCreated: { _ in })

        let result = try await call(
            MCVectorTools.tools(context: context), "install_plugin", .object(["id": .string("modrinth:abc")]))

        #expect(!result.isError)
        #expect(result.text.contains("Installed LuckPerms 5.5.95 as plugins/LuckPerms.jar"))
        #expect(result.structuredContent?["name"]?.stringValue == "LuckPerms")
        #expect(backend.withState { $0.projectLookups == ["modrinth:abc"] })
        #expect(await cache.record(for: PluginReference(source: .modrinth, key: "abc"))?.name == "LuckPerms")
    }
}
