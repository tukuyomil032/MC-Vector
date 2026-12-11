// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import AIAssistantCore
import Testing

@testable import AIAssistantUI

@MainActor
struct AssistantToolPermissionsPageTests {
    @Test func onlyAToolNeverAllowedByDefaultAsksBeforeItIsAllowed() {
        guard #available(macOS 26, *) else { return }
        #expect(AssistantToolPermissionsPage.needsConfirmation(to: .approve, default: .forbidden))
        #expect(AssistantToolPermissionsPage.needsConfirmation(to: .auto, default: .forbidden))
        #expect(!AssistantToolPermissionsPage.needsConfirmation(to: .forbidden, default: .forbidden))
        #expect(!AssistantToolPermissionsPage.needsConfirmation(to: .auto, default: .approve))
    }

    @Test func everyPermissionHasItsOwnTitleAndSymbol() {
        guard #available(macOS 26, *) else { return }
        let titles = ToolPermission.allCases.map(AssistantToolPermissionsPage.title)
        let symbols = ToolPermission.allCases.map(AssistantToolPermissionsPage.symbol)
        #expect(Set(titles).count == ToolPermission.allCases.count)
        #expect(Set(symbols).count == ToolPermission.allCases.count)
    }
}
