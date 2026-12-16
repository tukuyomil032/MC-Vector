// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct AssistantSessionsTests {
    @Test func eachServerHasItsOwnConversation() {
        #expect(AssistantSessions.key(for: "a") == "a")
        #expect(AssistantSessions.key(for: "a") != AssistantSessions.key(for: "b"))
    }

    @Test func noServerUsesTheNewServerConversation() {
        #expect(AssistantSessions.key(for: nil) == AssistantSessions.unboundKey)
    }
}
