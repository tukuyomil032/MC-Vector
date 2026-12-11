// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

/// `CoreBackend` forwards each tool to `CoreClient`; those calls need a started core and are
/// exercised through `FakeBackend` elsewhere. These cover what it adds on its own.
struct AssistantBackendTests {
    @Test func softwareNamesAreSpelledTheWayTheCoreCompares() throws {
        let backend = CoreBackend()
        #expect(backend.canonicalSoftware("paper") == "Paper")
        let other = try #require(backend.softwareOptions().last?.name)
        #expect(backend.canonicalSoftware(" \(other.uppercased()) ") == other)
        #expect(backend.canonicalSoftware("Unknown") == "Unknown")
        #expect(backend.canonicalSoftware(nil) == nil)
        #expect(backend.canonicalSoftware("  ") == nil)
    }

    /// The approval card's preview makes an upgrade plan with one backend; the tool runs it with another.
    @Test func everyBackendSeesTheSameUpgradePlans() async throws {
        let preview = CoreBackend()
        let tool = CoreBackend()
        #expect(preview.upgradePlans === tool.upgradePlans)
        try await preview.upgradePlans.store(
            "plan-1", serverID: "s", arguments: .object(["version": .string("1.21.11")]))
        #expect(
            try await tool.upgradePlans.take(serverID: "s", arguments: .object(["version": .string("1.21.11")]))
                == "plan-1")
    }
}
