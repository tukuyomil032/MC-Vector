// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassChoiceButtonTests {
    @Test func initializerPreservesOptionsTitlesAndSections() {
        let choice = GlassChoiceButton(
            symbol: "gearshape", selection: .constant("general"), options: ["general", "advanced"],
            title: { $0.uppercased() },
            section: { $0 == "general" ? "Basics" : "More" })
        #expect(choice.symbol == "gearshape")
        #expect(choice.options == ["general", "advanced"])
        #expect(choice.title("general") == "GENERAL")
        #expect(choice.section?("advanced") == "More")
    }

    @Test func initializerAllowsChoicesWithoutSymbolOrSections() {
        let choice = GlassChoiceButton(selection: .constant(1), options: [1, 2], title: { "\($0)" })
        #expect(choice.symbol == nil)
        #expect(choice.section == nil)
        #expect(choice.selection == 1)
    }
}
