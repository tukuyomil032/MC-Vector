// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import GlassKit

@MainActor
struct GlassChoiceListTests {
    @Test func arrowNavigationConsumesUpAndDownEvents() {
        let list = GlassChoiceList(
            options: ["one", "two", "three"], selection: "one", title: { $0 }, section: nil, pick: { _ in })
        #expect(list.move(1) == .handled)
        #expect(list.move(-1) == .handled)
    }

    /// Used to trap: an empty list indexed options[-1].
    @Test(arguments: [1, -1])
    func emptyOptionsKeyboardNavigationDoesNotIndex(step: Int) {
        let list = GlassChoiceList(options: [Int](), selection: 0, title: { "\($0)" }, section: nil, pick: { _ in })
        #expect(list.move(step) == .handled)
    }

    /// The public init (a popover of its own) has no section headings.
    @Test func aPlainListHasNoSections() {
        let list = GlassChoiceList(options: ["survival", "lobby"], selection: "lobby", title: { $0 }, pick: { _ in })
        #expect(list.section == nil)
        #expect(list.selection == "lobby")
        #expect(list.move(1) == .handled)
    }
}
