// SPDX-License-Identifier: AGPL-3.0-only
import Foundation
import Testing

@testable import AIAssistantUI

/// RelativeTime follows the host's UI language, not the Mac's: "Worked for 8秒" showed on an
/// English UI on a Japanese Mac.
@MainActor
@Suite(.serialized)
struct ComponentsTests {
    @Test func durationsUseTheHostLanguage() {
        let saved = AssistantStrings.locale
        defer { AssistantStrings.locale = saved }

        AssistantStrings.locale = { Locale(identifier: "en") }
        #expect(RelativeTime.duration(8) == "8s")
        #expect(RelativeTime.duration(125) == "2m 5s")

        AssistantStrings.locale = { Locale(identifier: "ja") }
        #expect(RelativeTime.duration(8) == "8秒")
    }
}
