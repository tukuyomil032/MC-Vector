// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import MCVectorAssistant
import Testing

@testable import MCVector

@MainActor
struct AssistantSettingsPaneTests {
    /// The key has English and Japanese in the string catalog (the test bundle has no .lproj).
    private func hasText(_ key: String) -> Bool {
        let entry = StringCatalog.entries[key]
        return entry?.english?.isEmpty == false && entry?.japanese?.isEmpty == false
    }

    @Test func theSidebarListsOnlyTheAssistantsOwnPage() {
        let listed = SettingsSection.app.pages
        #expect(listed.contains(.app(.assistant)))
        for hidden in [AppPane.assistantGeneral, .assistantModels, .assistantTools] {
            #expect(!listed.contains(.app(hidden)))
            // While one of them shows, the sidebar marks the assistant's page.
            #expect(SettingsPage.app(hidden).sidebarPage == .app(.assistant))
        }
        #expect(SettingsPage.app(.java).sidebarPage == .app(.java))
    }

    @Test func theAssistantPageOpensItsThreePages() {
        #expect(AssistantSettingsHub.entries.map(\.pane) == [.assistantGeneral, .assistantModels, .assistantTools])
        for entry in AssistantSettingsHub.entries {
            #expect(hasText(entry.titleKey) && hasText(entry.detailKey), "\(entry.pane)")
        }
        #expect(
            [AppPane.assistant, .assistantGeneral, .assistantModels, .assistantTools].allSatisfy {
                hasText($0.titleKey)
            })
    }

    @Test func eachAssistantPageSaysWhatItSets() {
        for page in [AssistantSettingsPane.Page.general, .models, .tools] {
            #expect(hasText(AssistantSettingsPane.headerKey(page)))
        }
    }

    @Test func everyToolIsOfferedWithItsDefault() {
        let groups = AssistantSettingsPane.toolGroups
        let catalog = MCVectorToolCatalog.groups
        #expect(groups.map(\.id) == catalog.map(\.id))
        for (group, source) in zip(groups, catalog) {
            #expect(group.tools.map(\.id) == source.tools.map(\.id))
            #expect(group.tools.map(\.defaultPermission) == source.tools.map(\.defaultPermission))
        }
    }

    @Test func everyToolAndGroupHasATitle() {
        for group in MCVectorToolCatalog.groups {
            #expect(hasText(group.titleKey), "\(group.id)")
            for tool in group.tools { #expect(hasText(tool.titleKey), "\(tool.id)") }
        }
    }

    @Test func deletingAServerIsNeverAllowedByDefault() {
        let tools = AssistantSettingsPane.toolGroups.flatMap(\.tools)
        #expect(tools.first { $0.id == "delete_server" }?.defaultPermission == .forbidden)
    }
}
