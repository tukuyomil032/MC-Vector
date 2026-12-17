// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AIAssistantCore
import Testing

@testable import AIAssistantUI

@MainActor
struct EffortSliderTests {
    /// A greyed-out Apple Intelligence row says why in a few words, and nothing once it can run.
    @Test func everyUnavailableStateHasAShortReason() {
        for availability in OnDeviceAvailability.allCases {
            let reason = ModelList.shortReason(availability)
            if availability == .available {
                #expect(reason == nil)
            } else {
                #expect(reason?.isEmpty == false)
                #expect((reason?.count ?? 0) <= 20)
            }
        }
    }

    @Test func theSecondLineNamesTheCLIOrThisMac() {
        #expect(ModelList.providerDetail(.claude) == "Claude")
        #expect(ModelList.providerDetail(.codex) == "Codex")
        #expect(ModelList.providerDetail(.appleIntelligence) != ProviderKind.appleIntelligence.displayName)
    }
}
