// SPDX-License-Identifier: GPL-3.0-or-later

import SwiftUI
import Testing

@testable import MCVector

@Suite("SettingsSidebar")
struct SettingsSidebarTests {
    private func boldRange(_ text: AttributedString) -> String? {
        text.runs.first { $0.font != nil }.map { String(text[$0.range].characters) }
    }

    @Test func theFirstMatchIsBoldIgnoringCase() {
        let text = SettingsSearchResultRow.highlighted("Font Size and font", query: "FONT")
        #expect(boldRange(text) == "Font")
        #expect(String(text.characters) == "Font Size and font")
    }

    @Test func spacesAroundTheQueryAreIgnored() {
        #expect(boldRange(SettingsSearchResultRow.highlighted("Wrap Lines", query: "  lines \n")) == "Lines")
    }

    @Test func noQueryOrNoMatchLeavesItPlain() {
        #expect(boldRange(SettingsSearchResultRow.highlighted("Theme", query: "")) == nil)
        #expect(boldRange(SettingsSearchResultRow.highlighted("Theme", query: "zzz")) == nil)
    }

    @Test func japaneseTitlesMatchToo() {
        #expect(boldRange(SettingsSearchResultRow.highlighted("フォントサイズ", query: "サイズ")) == "サイズ")
    }

    @Test(arguments: [("online", Color.green), ("offline", .secondary), ("crashed", .secondary)])
    func serverDotsShowTheStatus(status: String, color: Color) {
        #expect(SettingsServerCard.dotColor(status) == color)
    }

    @Test(arguments: ["starting", "stopping", "restarting", "anything"])
    func changingServersAreOrange(status: String) {
        #expect(SettingsServerCard.dotColor(status) == .orange)
    }

    @Test func pickingAnotherServerSwitchesToIt() {
        #expect(SettingsServerCard.switchTarget("b", current: "a") == "b")
        #expect(SettingsServerCard.switchTarget("b", current: nil) == "b")
    }

    @Test func pickingTheSameServerOrNothingStays() {
        #expect(SettingsServerCard.switchTarget("a", current: "a") == nil)
        #expect(SettingsServerCard.switchTarget(nil, current: "a") == nil)
    }
}
