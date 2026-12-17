// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import Testing

@testable import AIAssistantUI

struct RequestCardsTests {
    /// Claude and Codex name the approval buttons in English; the card shows them translated.
    @Test func theProvidersButtonTitlesHaveTranslations() {
        #expect(ApprovalCard.optionKey(forTitle: "Approve") == "native.assistant.approval.option.approve")
        #expect(
            ApprovalCard.optionKey(forTitle: "Approve for session")
                == "native.assistant.approval.option.approveForSession")
        #expect(ApprovalCard.optionKey(forTitle: "Decline") == "native.assistant.approval.option.decline")
        #expect(ApprovalCard.optionKey(forTitle: "Stop turn") == "native.assistant.approval.option.stopTurn")
    }

    @Test func otherTitlesAreShownAsTheyCome() {
        #expect(ApprovalCard.optionKey(forTitle: "Use version 2.1") == nil)
    }

    /// Apple Intelligence calls MC-Vector's tools in the app, by their bare names; the CLIs go
    /// through the mcvector MCP server. Both get the card's words; other MCP servers do not.
    @Test @MainActor func mcvectorToolsAreRecognisedWithOrWithoutTheMCPPrefix() {
        #expect(ServerAction.mcvectorToolName("mcp__mcvector__create_backup") == "create_backup")
        #expect(ServerAction.mcvectorToolName("create_backup") == "create_backup")
        #expect(ServerAction.mcvectorToolName("mcp__other__create_backup") == nil)
        #expect(ServerAction(toolName: "create_backup", input: nil) != nil)
        #expect(ServerAction(toolName: "mcp__other__create_backup", input: nil) == nil)
    }
}
