// SPDX-License-Identifier: GPL-3.0-or-later

import CoreGraphics
import GlassKit
import Testing

@testable import MCVector

/// The Files toolbar's sizes and how its right side folds as the window narrows.
@Suite("FilesToolbar")
@MainActor
struct FilesToolbarTests {
    private let left = ["back", "forward"]
    /// Finder's default right side: everything after the flexible space.
    private let right = Array(
        ToolbarLayout.finderDefaults.drop { $0 != ToolbarLayout.flexToken }.dropFirst())

    /// The narrowest window that fits `groups` with » beside `left` and search.
    private func neededWidth(_ groups: [[String]], searchExpanded: Bool = false) -> CGFloat {
        FilesToolbar.reservedWidth(left: left, searchExpanded: searchExpanded)
            + FilesToolbar.width(of: groups + [["overflow"]])
    }

    // MARK: Sizes

    @Test func menusAreWiderThanButtons() {
        for id in ["group", "new", "viewMenu"] {
            #expect(FilesToolbar.slotWidth(id, alone: true) == GlassTuning.toolbarMenuWidth)
            #expect(FilesToolbar.slotWidth(id, alone: false) == GlassTuning.toolbarMenuWidth)
        }
    }

    @Test func aLoneButtonIsRoundAndAGroupedOneIsWider() {
        #expect(FilesToolbar.slotWidth("trash", alone: true) == GlassTuning.toolbarHeight)
        #expect(FilesToolbar.slotWidth("trash", alone: false) == GlassTuning.toolbarButtonWidth)
        #expect(FilesToolbar.slotWidth(ToolbarLayout.flexToken, alone: true) == 64)
    }

    @Test func groupWidthsAddPaddingOnlyToGroupsOfSeveralAndGapsBetween() {
        #expect(FilesToolbar.width(of: []) == 0)
        #expect(FilesToolbar.width(of: [["trash"]]) == GlassTuning.toolbarHeight)
        #expect(
            FilesToolbar.width(of: [["rename", "trash"]])
                == GlassTuning.toolbarButtonWidth * 2 + GlassTuning.groupPadding * 2)
        #expect(
            FilesToolbar.width(of: [["trash"], ["finder"]])
                == GlassTuning.toolbarHeight * 2 + GlassTuning.groupGap)
    }

    @Test func theReservedWidthGrowsWithTheLeftSideAndAnOpenSearch() {
        let closed = FilesToolbar.reservedWidth(left: left, searchExpanded: false)
        let open = FilesToolbar.reservedWidth(left: left, searchExpanded: true)
        #expect(open - closed == FilesToolbar.searchFieldWidth - GlassTuning.toolbarHeight)
        #expect(FilesToolbar.reservedWidth(left: [], searchExpanded: false) < closed)
        #expect(closed >= FilesToolbar.toolbarChrome)
    }

    @Test(arguments: [
        (["a"], 0, true), (["a", "b"], 0, false), (["a", "space-1", "b"], 0, true), (["a", "space-1", "b"], 2, true),
        (["a", "b", "space-1"], 1, false),
    ])
    func aloneMeansSpacesOnBothSides(tokens: [String], index: Int, alone: Bool) {
        #expect(FilesToolbar.isAlone(index, in: tokens) == alone)
    }

    // MARK: Folding

    @Test func aWideWindowShowsEverythingWithOverflowLast() {
        let fit = FilesToolbar.fit(right: right, left: left, windowWidth: 4_000, searchExpanded: false)
        #expect(fit.overflow.isEmpty)
        #expect(fit.groups.last == ["overflow"])
        #expect(fit.groups.dropLast() == ArraySlice(ToolbarLayout.groups(of: right)))
    }

    @Test func overflowSitsRightOfSearch() {
        for width: CGFloat in [4_000, 600] {
            let fit = FilesToolbar.fit(right: right, left: left, windowWidth: width, searchExpanded: false)
            let shown = FilesToolbar.ordered(fit.groups)
            #expect(shown.suffix(2) == [["search"], ["overflow"]])
            #expect(shown.dropLast(2) == fit.groups.dropLast())
        }
    }

    @Test func atTheExactWidthNothingFolds() {
        let groups = ToolbarLayout.groups(of: right)
        let fit = FilesToolbar.fit(right: right, left: left, windowWidth: neededWidth(groups), searchExpanded: false)
        #expect(fit.overflow.isEmpty)
        #expect(fit.groups.flatMap { $0 }.contains("icons"))
    }

    @Test func onePointNarrowerTheViewsFoldIntoAMenu() {
        let groups = ToolbarLayout.groups(of: right)
        let fit = FilesToolbar.fit(
            right: right, left: left, windowWidth: neededWidth(groups) - 1, searchExpanded: false)
        let shown = fit.groups.flatMap { $0 }
        #expect(shown.contains("viewMenu"))
        #expect(!shown.contains("icons"))
        #expect(fit.overflow.isEmpty)
    }

    @Test func narrowerStillTheLastGroupsMoveIntoOverflowInOrder() {
        let fit = FilesToolbar.fit(right: right, left: left, windowWidth: 600, searchExpanded: false)
        #expect(!fit.overflow.isEmpty)
        let shown = fit.groups.dropLast().flatMap { $0 }
        // What is shown plus what overflowed is the folded bar, in order.
        let folded = ToolbarLayout.groups(of: right).map { group in
            group.contains("icons") ? group.filter { !FilesToolbar.viewModes.contains($0) } + ["viewMenu"] : group
        }.flatMap { $0 }
        #expect(shown + fit.overflow == folded)
        #expect(
            FilesToolbar.width(of: fit.groups) <= 600 - FilesToolbar.reservedWidth(left: left, searchExpanded: false))
    }

    @Test func anOpenSearchFoldsSooner() {
        let groups = ToolbarLayout.groups(of: right)
        let width = neededWidth(groups)
        #expect(
            FilesToolbar.fit(right: right, left: left, windowWidth: width, searchExpanded: false).groups.flatMap { $0 }
                .contains("icons"))
        #expect(
            !FilesToolbar.fit(right: right, left: left, windowWidth: width, searchExpanded: true).groups.flatMap { $0 }
                .contains("icons"))
    }

    @Test func aTinyWindowPutsEveryGroupInOverflow() {
        let fit = FilesToolbar.fit(right: right, left: left, windowWidth: 10, searchExpanded: false)
        #expect(fit.groups == [["overflow"]])
        #expect(!fit.overflow.isEmpty)
    }

    @Test func anEmptyRightSideStillHasOverflowForTheServerActions() {
        let fit = FilesToolbar.fit(right: [], left: left, windowWidth: 1_000, searchExpanded: false)
        #expect(fit.groups == [["overflow"]])
        #expect(fit.overflow.isEmpty)
    }

    @Test func foldingKeepsGroupsWithoutViewsAsTheyAre() {
        let right = ["rename", "trash", "space-1", "finder"]
        let fit = FilesToolbar.fit(
            right: right, left: left, windowWidth: neededWidth([["rename", "trash"], ["finder"]]) - 1,
            searchExpanded: false)
        #expect(!fit.groups.flatMap { $0 }.contains("viewMenu"))
        #expect(fit.overflow == ["finder"])
    }
}
