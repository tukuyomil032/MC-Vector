// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import MCPKit
import MCVectorCore
import Testing

@testable import MCVectorAssistant

@MainActor
struct PreviewProjectRecordTests {
    private let localizer: MCVectorAssistantLocalizer = { key, arguments in
        MCVectorAssistantLocalization.substitute(
            key + "|" + arguments.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "),
            [:]
        )
    }

    @Test func installPreviewFetchesAndCachesAProjectThatWasNotSearched() async {
        let backend = FakeBackend()
        let project = PluginProject.modrinth(projectId: "abc")
        backend.withState {
            $0.versions = [
                PluginVersionRecord(
                    id: "v14", name: "1.4", gameVersions: ["1.21.4"], loaders: ["paper"], published: nil)
            ]
            $0.projectRecords["modrinth:abc"] = pluginRecord(
                project: project, name: "LuckPerms", summary: "Permissions management for Minecraft.",
                iconURL: "https://cdn.example.test/luckperms.png")
        }
        let cache = PluginRecordCache()
        let provider = MCVectorPreviewProvider(
            binding: ServerBinding(serverID: "srv", control: nil), backend: backend, plugins: cache,
            localizer: localizer)

        guard
            case .plugin(let plugin)? = await provider.preview(
                toolName: "install_plugin", arguments: .object(["id": .string("modrinth:abc")]))
        else {
            Issue.record("expected a plugin preview")
            return
        }

        #expect(plugin.name == "LuckPerms")
        #expect(plugin.iconURL == "https://cdn.example.test/luckperms.png")
        #expect(plugin.description == "Permissions management for Minecraft.")
        #expect(plugin.projectURL == "https://example.test/LuckPerms")
        #expect(await cache.record(for: PluginReference(source: .modrinth, key: "abc"))?.name == "LuckPerms")
        #expect(backend.withState { $0.projectLookups == ["modrinth:abc"] })
    }
}
