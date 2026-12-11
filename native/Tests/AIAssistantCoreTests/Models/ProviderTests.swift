// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Tests for the composer chip's model name and effort. Not the original Droppy Code.
import Testing

@testable import AIAssistantCore

struct ProviderTests {
    private func option(_ id: String, name: String, detail: String?) -> ModelOption {
        ModelOption(
            id: id, name: name, detail: detail, efforts: ["low", "high"], defaultEffort: nil, isDefault: id == "default"
        )
    }

    @Test func theDefaultModelShowsTheModelItStandsFor() {
        let model = option(
            "default", name: "Default (recommended)", detail: "Opus 5.5 · Best for everyday, complex tasks")
        #expect(model.resolvedChipName == "Opus 5.5")
    }

    @Test func otherModelsKeepTheirShortName() {
        #expect(option("opus", name: "Opus 5.5", detail: "For complex work").resolvedChipName == "Opus 5.5")
        #expect(option("default", name: "Default (recommended)", detail: nil).resolvedChipName == "Default")
        #expect(option("default", name: "Default (recommended)", detail: "No separator").resolvedChipName == "Default")
    }

    @Test func anUnsetEffortShowsNothing() {
        #expect(ModelOption.chipEffortTitle(nil, defaultEffort: nil) == nil)
        #expect(ModelOption.chipEffortTitle("", defaultEffort: nil) == nil)
    }

    @Test func aPickedOrDefaultEffortShowsItsTitle() {
        #expect(ModelOption.chipEffortTitle("high", defaultEffort: nil) == "High")
        #expect(ModelOption.chipEffortTitle(nil, defaultEffort: "xhigh") == "Extra High")
        #expect(ModelOption.chipEffortTitle("low", defaultEffort: "high") == "Low")
    }
}
