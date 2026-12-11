// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVectorAssistant

struct ServerControlTests {
    @Test func placeholdersAreReplacedByName() {
        #expect(
            MCVectorAssistantLocalization.substitute("Write {path} ({count})", ["path": "a.yml", "count": "3"])
                == "Write a.yml (3)")
        #expect(MCVectorAssistantLocalization.substitute("No placeholders", ["x": "y"]) == "No placeholders")
        #expect(MCVectorAssistantLocalization.substitute("{missing}", [:]) == "{missing}")
    }

    @Test func theBundleLocalizerKeepsUnknownKeys() {
        #expect(
            MCVectorAssistantLocalization.bundleLocalizer("native.assistant.no.such.key", [:])
                == "native.assistant.no.such.key")
    }

    @MainActor
    @Test func aControlReportsItsStateAndLogs() async throws {
        let control = FakeServerControl()
        control.lines = ["a", "b", "c"]
        try await control.start()
        #expect(control.isRunning)
        #expect(control.recentLogLines(limit: 2) == ["b", "c"])
        try await control.stop()
        #expect(!control.isRunning)
    }
}
