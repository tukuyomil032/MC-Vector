// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AIAssistantCore
import Testing

@testable import AIAssistantUI

@MainActor
struct AssistantGeneralSettingsPageTests {
    /// System Settings helps only while Apple Intelligence is off; a download only needs time.
    @Test func theSettingsButtonShowsOnlyWhileAppleIntelligenceIsOff() {
        let offering = OnDeviceAvailability.allCases.filter { OnDeviceStatusCard.offersSettings($0) }
        #expect(offering == [.appleIntelligenceNotEnabled])
        #expect(!OnDeviceStatusCard.offersSettings(nil))
    }

    @Test func everyStateReadsAsAStatus() {
        for availability in OnDeviceAvailability.allCases {
            #expect(!OnDeviceStatusCard.statusText(availability).isEmpty)
        }
        #expect(!OnDeviceStatusCard.statusText(nil).isEmpty)
    }
}
