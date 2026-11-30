// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// The missing-Java alert's message (RootView).
@Suite("RootView")
@MainActor
struct RootViewTests {
    // The test bundle has no strings, so the message is made of its keys.
    let servers = [Fixtures.server("a", name: "Lobby", version: "1.21.10")]

    @Test func withASystemJavaTheMessageNamesIt() {
        let pending = ServerRuntime.PendingJava(serverID: "a", action: .start, required: 21, systemMajor: 17)
        let message = RootView.missingJavaText(pending, servers: servers)
        #expect(message == "native.java.missingMessage\nnative.java.missingSystem")
    }

    @Test func withoutOneItSaysThereIsNone() {
        let pending = ServerRuntime.PendingJava(serverID: "a", action: .restart, required: 21, systemMajor: nil)
        let message = RootView.missingJavaText(pending, servers: servers)
        #expect(message == "native.java.missingMessage\nnative.java.missingNoSystem")
    }

    @Test func anUnknownServerStillGetsAMessage() {
        let pending = ServerRuntime.PendingJava(serverID: "gone", action: .start, required: 8, systemMajor: nil)
        #expect(!RootView.missingJavaText(pending, servers: servers).isEmpty)
    }

    @Test func theMessagesPlaceholdersMatch() throws {
        let message = try #require(StringCatalog.entries["native.java.missingMessage"]?.english)
        #expect(Set(StringCatalog.placeholders(in: message)) == ["name", "version", "major"])
        let system = try #require(StringCatalog.entries["native.java.missingSystem"]?.english)
        #expect(StringCatalog.placeholders(in: system) == ["major"])
    }

    @Test func theAlertTextsAreTranslated() {
        for key in [
            "native.java.missingTitle", "native.java.missingMessage", "native.java.missingSystem",
            "native.java.missingNoSystem", "native.java.downloadAndStart", "native.java.startWithSystem",
            "native.notPorted",
        ] {
            #expect(StringCatalog.entries[key]?.japanese != nil, "\(key)")
        }
    }
}
