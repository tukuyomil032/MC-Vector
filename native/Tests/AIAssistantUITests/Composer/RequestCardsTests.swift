// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import Testing

@testable import AIAssistantUI

struct RequestCardsTests {
    /// Claude and Codex name the approval buttons in English; the card shows them translated.
    @Test func theProvidersButtonTitlesHaveTranslations() {
        guard #available(macOS 26, *) else { return }
        #expect(ApprovalCard.optionKey(forTitle: "Approve") == "native.assistant.approval.option.approve")
        #expect(
            ApprovalCard.optionKey(forTitle: "Approve for session")
                == "native.assistant.approval.option.approveForSession")
        #expect(ApprovalCard.optionKey(forTitle: "Decline") == "native.assistant.approval.option.decline")
        #expect(ApprovalCard.optionKey(forTitle: "Stop turn") == "native.assistant.approval.option.stopTurn")
    }

    @Test func otherTitlesAreShownAsTheyCome() {
        guard #available(macOS 26, *) else { return }
        #expect(ApprovalCard.optionKey(forTitle: "Use version 2.1") == nil)
    }
}
