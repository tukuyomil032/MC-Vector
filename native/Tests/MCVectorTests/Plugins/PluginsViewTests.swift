// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

/// The pager under the search results (Pager in PluginsView.swift).
@Suite("PluginsView")
struct PluginsViewTests {
    @Test func aKnownTotalShowsPageOfPages() {
        #expect(Pager.pageLabel(page: 0, pageCount: 12) == "1 / 12")
        #expect(Pager.pageLabel(page: 11, pageCount: 12) == "12 / 12")
    }

    @Test func anUnknownTotalShowsThePageAlone() {
        #expect(Pager.pageLabel(page: 2, pageCount: nil) == L10n.t("plugins.browser.pageLabel", ["current": 3]))
    }

    @Test func aTypedPageGoesThereCountingFromZero() {
        #expect(Pager.jumpTarget("3", pageCount: 12) == 2)
        #expect(Pager.jumpTarget(" 1 ", pageCount: 12) == 0)
    }

    @Test func aPagePastTheEndGoesToTheLast() {
        #expect(Pager.jumpTarget("99", pageCount: 12) == 11)
    }

    @Test func withoutATotalAnyPageIsAllowed() {
        #expect(Pager.jumpTarget("99", pageCount: nil) == 98)
    }

    @Test(arguments: ["", "0", "-2", "abc", "1.5"])
    func otherInputGoesNowhere(field: String) {
        #expect(Pager.jumpTarget(field, pageCount: 12) == nil)
    }
}
