// SPDX-License-Identifier: AGPL-3.0-only
// Tests for a modified version of Droppy Code (see Sources/AIAssistantUI/NOTICE.md).

import Testing

@testable import AIAssistantUI

/// The plugin card's "Minecraft" row: oldest to newest, whatever order the site lists them in.
struct ApprovalPreviewViewsTests {
    @Test func theRangeRunsFromTheOldestToTheNewest() {
        // Modrinth lists LuckPerms' versions with 26.x first and 1.8.x last.
        #expect(GameVersionText.range(["26.4", "26.1.2", "1.21.10", "1.8.9"]) == "1.8.9 – 26.4")
        #expect(GameVersionText.range(["1.20.4", "1.21.4"]) == "1.20.4 – 1.21.4")
    }

    @Test func numbersAreComparedAsNumbers() {
        #expect(GameVersionText.range(["1.10", "1.9"]) == "1.9 – 1.10")
        #expect(GameVersionText.isOlder("1.21", "1.21.1"))
        #expect(!GameVersionText.isOlder("1.21.1", "1.21"))
    }

    @Test func oneVersionIsShownAlone() {
        #expect(GameVersionText.range(["1.21.10"]) == "1.21.10")
        #expect(GameVersionText.range(["1.21.10", "1.21.10"]) == "1.21.10")
        #expect(GameVersionText.range([]) == "")
    }

    @Test func textThatIsNotANumberSortsLast() {
        #expect(GameVersionText.range(["24w14a", "1.20.6"]) == "1.20.6 – 24w14a")
    }
}
