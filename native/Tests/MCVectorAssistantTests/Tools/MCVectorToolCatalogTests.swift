import AIAssistantCore
// SPDX-License-Identifier: GPL-3.0-or-later
import Testing

@testable import MCVectorAssistant

struct MCVectorToolCatalogTests {
    @Test func groupsHaveUniqueToolsAndExpectedPermissions() {
        let groups = MCVectorToolCatalog.groups
        #expect(groups.map(\.id) == ["properties", "plugins", "server", "players", "backups", "files"])
        let tools = groups.flatMap(\.tools)
        #expect(Set(tools.map(\.id)).count == tools.count)
        #expect(tools.first { $0.id == "delete_server" }?.defaultPermission == .forbidden)
        #expect(tools.first { $0.id == "restore_backup" }?.defaultPermission == .alwaysConfirm)
        #expect(tools.allSatisfy { $0.titleKey == "native.assistant.tool." + $0.id })
    }
}
