// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct AssistantSessionsTests {
    @Test func eachServerHasItsOwnConversation() {
        guard #available(macOS 26, *) else { return }
        #expect(AssistantSessions.key(for: "a") == "a")
        #expect(AssistantSessions.key(for: "a") != AssistantSessions.key(for: "b"))
    }

    @Test func noServerUsesTheNewServerConversation() {
        guard #available(macOS 26, *) else { return }
        #expect(AssistantSessions.key(for: nil) == AssistantSessions.unboundKey)
    }
}
