// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct AssistantViewsTests {
    @Test func theSwitchSaysWhereTheAssistantGoes() {
        #expect(AssistantContent.switchTitleKey(to: .window) == "native.assistant.toWindow")
        #expect(AssistantContent.switchTitleKey(to: .panel) == "native.assistant.toPanel")
        #expect(AssistantContent.switchSymbol(to: .window) != AssistantContent.switchSymbol(to: .panel))
    }

    @Test func bothSwitchTitlesHaveText() {
        for key in [AssistantContent.switchTitleKey(to: .window), AssistantContent.switchTitleKey(to: .panel)] {
            let entry = StringCatalog.entries[key]
            #expect(entry?.english?.isEmpty == false && entry?.japanese?.isEmpty == false, "\(key)")
        }
    }

    @Test func theSidebarButtonSaysWhatItWillDo() {
        #expect(AssistantContent.sidebarTitleKey(showing: true) == "native.assistant.history.hideSidebar")
        #expect(AssistantContent.sidebarTitleKey(showing: false) == "native.assistant.history.showSidebar")
    }
}
