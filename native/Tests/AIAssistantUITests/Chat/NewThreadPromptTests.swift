// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import Foundation
import Testing

@testable import AIAssistantUI

struct NewThreadPromptTests {
    @Test func aConversationAlwaysGetsTheSameTitle() {
        let id = UUID()
        let first = NewThreadPrompt.titleIndex(for: id, count: 8)
        #expect((0..<20).allSatisfy { _ in NewThreadPrompt.titleIndex(for: id, count: 8) == first })
    }

    @Test func theIndexStaysInRange() {
        for _ in 0..<200 {
            let index = NewThreadPrompt.titleIndex(for: UUID(), count: 8)
            #expect((0..<8).contains(index))
        }
        #expect(NewThreadPrompt.titleIndex(for: UUID(), count: 0) == 0)
    }

    @Test func differentConversationsSpreadOverTheTitles() {
        let picks = Set((0..<200).map { _ in NewThreadPrompt.titleIndex(for: UUID(), count: 8) })
        #expect(picks.count >= 6)
    }

    @Test func everyTitleHasItsOwnKey() {
        let keys = (NewThreadPrompt.serverTitles + NewThreadPrompt.newServerTitles).map(\.key)
        #expect(Set(keys).count == keys.count)
        #expect(NewThreadPrompt.serverTitles.count == 8)
    }
}
