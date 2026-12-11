// SPDX-License-Identifier: GPL-3.0-or-later

import AIAssistantCore
import Testing

@testable import MCVector

struct PluginVersionChoicePreviewTests {
    @Test func theCardKeepsTheToolsJudgementAndDate() {
        let choice = PluginVersionChoice(
            preview: PreviewPluginVersion(
                id: "v1", name: "2.21.0", gameVersions: ["1.21.4"], loaders: ["paper"],
                published: "2026-11-02T10:00:00Z", compatible: false))
        #expect(choice.id == "v1")
        #expect(choice.name == "2.21.0")
        #expect(!choice.isCompatible)
        #expect(choice.published != nil)
    }

    @Test func aMissingOrBadDateIsLeftEmpty() {
        let choice = PluginVersionChoice(
            preview: PreviewPluginVersion(
                id: "v2", name: "x", gameVersions: [], loaders: [], published: "yesterday", compatible: true))
        #expect(choice.published == nil)
    }
}
