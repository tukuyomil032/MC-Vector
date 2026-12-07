// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import GlassKit
import Testing

@testable import MCVector

/// A layout saved under a key of its own, removed when the test ends.
@MainActor
private final class StoredLayout {
    let key = "test.files.toolbar.\(UUID().uuidString)"
    let layout: ToolbarLayout

    init(
        _ tokens: [String]? = nil, defaults: [String] = ToolbarLayout.defaults,
        allItems: [String] = ToolbarLayout.allItems
    ) {
        if let tokens { UserDefaults.standard.set(tokens, forKey: key) }
        layout = ToolbarLayout(key: key, defaults: defaults, allItems: allItems)
    }

    func reopen(defaults: [String] = ToolbarLayout.defaults, allItems: [String] = ToolbarLayout.allItems)
        -> ToolbarLayout
    {
        ToolbarLayout(key: key, defaults: defaults, allItems: allItems)
    }

    var saved: [String]? { UserDefaults.standard.stringArray(forKey: key) }

    deinit {
        UserDefaults.standard.removeObject(forKey: key)
        UserDefaults.standard.removeObject(forKey: key + ".flexAdded")
    }
}

@Suite("ToolbarLayout")
@MainActor
struct ToolbarLayoutTests {
    // MARK: Loading and saving

    @Test func startsWithTheDefaultsWhenNothingIsSaved() {
        let stored = StoredLayout()
        #expect(stored.layout.tokens == ToolbarLayout.defaults)
        #expect(stored.layout.isDefault)
        #expect(stored.saved == nil)
    }

    @Test func savesEveryChange() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.remove("rename")
        #expect(stored.saved == ["icons"])
        #expect(stored.reopen().tokens == ["icons"])
    }

    @Test func dropsUnknownTokensWhenLoading() {
        let stored = StoredLayout(["icons", "nonsense", "space-1", "rename"])
        #expect(stored.layout.tokens == ["icons", "space-1", "rename"])
        #expect(stored.saved == ["icons", "space-1", "rename"])
    }

    @Test func removesTheStoredEnclosingFolderToken() {
        let stored = StoredLayout(["back", "forward", "up", "space-1", "icons"])
        #expect(stored.layout.tokens == ["back", "forward", "space-1", "icons"])
        #expect(stored.saved == ["back", "forward", "space-1", "icons"])
    }

    @Test func removesLeadingUpAndItsOrphanedSpace() {
        let stored = StoredLayout(["up", "space-1", "icons"])
        #expect(stored.layout.tokens == ["icons"])
        #expect(stored.saved == ["icons"])
    }

    @Test func addsTheFlexibleSpaceAfterBackAndForwardOnce() {
        let stored = StoredLayout(
            ["back", "forward", "space-1", "icons", "search"], defaults: ToolbarLayout.finderDefaults,
            allItems: ToolbarLayout.finderItems)
        #expect(stored.layout.tokens == ["back", "forward", "flex", "icons"])

        stored.layout.remove("flex")
        let reopened = stored.reopen(defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        #expect(!reopened.tokens.contains("flex"))
    }

    @Test func addsTheFlexibleSpaceAtTheStartWithoutForward() {
        let stored = StoredLayout(
            ["icons", "list"], defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        #expect(stored.layout.tokens == ["flex", "icons", "list"])
    }

    @Test func keepsAnExistingFlexibleSpaceWhereItIs() {
        let stored = StoredLayout(
            ["icons", "flex", "back"], defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        #expect(stored.layout.tokens == ["icons", "flex", "back"])
    }

    @Test func doesNotAddAFlexibleSpaceWhereTheBarHasNone() {
        let stored = StoredLayout(["back", "forward", "icons"])
        #expect(!stored.layout.tokens.contains("flex"))
    }

    @Test func resetBringsBackTheDefaults() {
        let stored = StoredLayout(["icons"])
        #expect(!stored.layout.isDefault)
        stored.layout.reset()
        #expect(stored.layout.isDefault)
        #expect(stored.saved == ToolbarLayout.defaults)
    }

    @Test func landingWaveListsButtonsInBarOrderWithoutSpaces() {
        let stored = StoredLayout(["back", "space-1", "icons", "flex", "trash"])
        #expect(stored.layout.landingWave == ["back", "icons", "trash"])
    }

    @Test func droppingTheDefaultSetLandsItAsAWave() {
        let stored = StoredLayout(["icons"])
        let before = GlassBarDrag.shared.landing.count
        stored.layout.glassEditing.drop(
            GlassBarHover(dragged: ToolbarLayout.defaultSetToken, target: "icons", placement: .onto))
        #expect(stored.layout.isDefault)
        #expect(GlassBarDrag.shared.landing.count == before + 1)
        #expect(GlassBarDrag.shared.landing.ids == stored.layout.landingWave)
    }

    // MARK: Groups, spaces and sides

    @Test func isSpaceMatchesEverySpaceToken() {
        #expect(ToolbarLayout.isSpace("space"))
        #expect(ToolbarLayout.isSpace("space-1"))
        #expect(ToolbarLayout.isSpace("space-new-2"))
        #expect(!ToolbarLayout.isSpace("flex"))
        #expect(!ToolbarLayout.isSpace("search"))
    }

    @Test func groupsAreRunsOfButtonsBetweenSpaces() {
        #expect(
            ToolbarLayout.groups(of: ["a", "b", "space-1", "c", "space-2", "d", "e"]) == [
                ["a", "b"], ["c"], ["d", "e"],
            ])
        #expect(ToolbarLayout.groups(of: []) == [])
        #expect(ToolbarLayout.groups(of: ["space-1"]) == [])
    }

    @Test func editingGroupsShowEachSpaceOnItsOwn() {
        #expect(
            ToolbarLayout.editingGroups(of: ["a", "b", "space-1", "c", "space-2", "space-3", "d"])
                == [["a", "b"], ["space-1"], ["c"], ["space-2"], ["space-3"], ["d"]])
        #expect(ToolbarLayout.editingGroups(of: ["space-1"]) == [["space-1"]])
    }

    @Test func sidesSplitAtTheFlexibleSpace() {
        let stored = StoredLayout(
            ["back", "forward", "flex", "icons", "space-1", "trash"], defaults: ToolbarLayout.finderDefaults,
            allItems: ToolbarLayout.finderItems)
        #expect(stored.layout.sides.left == ["back", "forward"])
        #expect(stored.layout.sides.right == ["icons", "space-1", "trash"])
    }

    @Test func withoutAFlexibleSpaceEverythingIsOnTheRight() {
        let stored = StoredLayout(["back", "space-1", "icons"])
        #expect(stored.layout.sides.left.isEmpty)
        #expect(stored.layout.sides.right == ["back", "space-1", "icons"])
    }

    @Test func spacesListsTheSpacesShown() {
        let stored = StoredLayout(["icons", "space-1", "rename", "space-2", "trash"])
        #expect(stored.layout.spaces == ["space-1", "space-2"])
    }

    @Test func availableIsEveryItemNotOnTheBar() {
        let stored = StoredLayout(["icons", "list"])
        #expect(!stored.layout.available.contains("icons"))
        #expect(stored.layout.available.contains("trash"))
        #expect(stored.layout.available.count == ToolbarLayout.allItems.count - 2)
    }

    @Test(arguments: [
        (["space-1", "icons"], ["icons"]),
        (["icons", "space-1"], ["icons"]),
        (["icons", "space-1", "space-2", "list"], ["icons", "space-1", "list"]),
        (["icons", "space-1", "flex", "list"], ["icons", "flex", "list"]),
        (["icons", "flex", "space-1", "list"], ["icons", "flex", "list"]),
        ([], []),
    ])
    func tidyingDropsSpacesThatSeparateNothing(input: [String], expected: [String]) {
        #expect(ToolbarLayout.tidied(input) == expected)
    }

    @Test func removingAButtonTidiesTheSpacesAroundIt() {
        let stored = StoredLayout(["icons", "space-1", "rename", "space-2", "trash"])
        stored.layout.remove("rename")
        #expect(stored.layout.tokens == ["icons", "space-1", "trash"])
    }

    // MARK: Hover

    @Test func hoveringShowsTheDropWithoutSavingIt() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.hover = GlassBarHover(dragged: "info", target: "rename", placement: .onto)
        #expect(stored.layout.shownTokens == ["icons", "space-1", "rename", "info"])
        #expect(stored.layout.tokens == ["icons", "space-1", "rename"])
        #expect(stored.saved == ["icons", "space-1", "rename"])
    }

    @Test func hoveringNewSpacesAreMarkedAsNotDropTargets() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.hover = GlassBarHover(dragged: "info", target: "space-1", placement: .alone)
        let added = stored.layout.shownTokens.filter { $0.hasPrefix(ToolbarLayout.newSpacePrefix) }
        #expect(added.count == 1)
    }

    @Test func hoveringOverAnUnknownTargetShowsTheBarAsItIs() {
        let stored = StoredLayout(["icons", "rename"])
        stored.layout.hover = GlassBarHover(dragged: "info", target: "nowhere", placement: .before)
        #expect(stored.layout.shownTokens == ["icons", "rename"])
    }

    @Test func droppingEndsTheHover() {
        let stored = StoredLayout(["icons", "rename"])
        stored.layout.hover = GlassBarHover(dragged: "info", target: "rename", placement: .after)
        stored.layout.drop(GlassBarHover(dragged: "info", target: "rename", placement: .after))
        #expect(stored.layout.hover == nil)
    }

    // MARK: Drops

    @Test func beforeTheFirstButtonOfAGroupJoinsIt() {
        let stored = StoredLayout(["icons", "space-1", "rename", "trash"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "rename", placement: .before))
        #expect(stored.layout.tokens == ["icons", "space-1", "info", "rename", "trash"])
    }

    @Test func afterTheLastButtonOfAGroupJoinsIt() {
        let stored = StoredLayout(["rename", "trash", "space-1", "icons"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "trash", placement: .after))
        #expect(stored.layout.tokens == ["rename", "trash", "info", "space-1", "icons"])
    }

    @Test func ontoAButtonJoinsItsGroupAfterIt() {
        let stored = StoredLayout(["icons", "space-1", "rename", "trash"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "rename", placement: .onto))
        #expect(stored.layout.tokens == ["icons", "space-1", "rename", "info", "trash"])
    }

    @Test func theSidesOfASpaceJoinTheGroupsBesideIt() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .before))
        #expect(stored.layout.tokens == ["icons", "info", "space-1", "rename"])

        stored.layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .after))
        #expect(stored.layout.tokens == ["icons", "space-1", "info", "rename"])
    }

    @Test func theMiddleOfASpaceMakesAGroupOfItsOwn() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .alone))
        #expect(ToolbarLayout.groups(of: stored.layout.tokens) == [["icons"], ["info"], ["rename"]])
    }

    @Test func theMiddleOfTheFlexibleSpaceStartsTheRightSideOnItsOwn() {
        let stored = StoredLayout(
            ["back", "flex", "icons"], defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        stored.layout.drop(GlassBarHover(dragged: "info", target: "flex", placement: .alone))
        #expect(stored.layout.sides.left == ["back"])
        #expect(ToolbarLayout.groups(of: stored.layout.sides.right) == [["info"], ["icons"]])
    }

    @Test func aDroppedSpaceSplitsTheGroup() {
        let stored = StoredLayout(["rename", "trash"])
        stored.layout.drop(GlassBarHover(dragged: ToolbarLayout.spaceToken, target: "trash", placement: .before))
        #expect(ToolbarLayout.groups(of: stored.layout.tokens) == [["rename"], ["trash"]])
        let space = stored.layout.tokens[1]
        #expect(ToolbarLayout.isSpace(space))
        #expect(!space.hasPrefix(ToolbarLayout.newSpacePrefix))
    }

    @Test func aSpaceInTheMiddleOfASpaceDoesNotMakeTwo() {
        let stored = StoredLayout(["rename", "space-1", "trash"])
        stored.layout.drop(GlassBarHover(dragged: ToolbarLayout.spaceToken, target: "space-1", placement: .alone))
        #expect(stored.layout.tokens.filter(ToolbarLayout.isSpace).count == 1)
    }

    @Test func movingAButtonTakesItFromWhereItWas() {
        let stored = StoredLayout(["icons", "space-1", "rename", "trash"])
        stored.layout.drop(GlassBarHover(dragged: "trash", target: "icons", placement: .before))
        #expect(stored.layout.tokens == ["trash", "icons", "space-1", "rename"])
    }

    @Test func movingTheLastButtonOfAGroupAwayTidiesItsSpace() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        stored.layout.drop(GlassBarHover(dragged: "rename", target: "icons", placement: .after))
        #expect(stored.layout.tokens == ["icons", "rename"])
    }

    @Test func theDefaultSetPutsTheDefaultsBack() {
        let stored = StoredLayout(["icons"])
        stored.layout.drop(GlassBarHover(dragged: ToolbarLayout.defaultSetToken, target: "icons", placement: .onto))
        #expect(stored.layout.isDefault)
    }

    @Test func searchAndUnknownItemsCannotBeDropped() {
        let stored = StoredLayout(["icons", "rename"])
        stored.layout.drop(GlassBarHover(dragged: "viewMenu", target: "icons", placement: .before))
        #expect(stored.layout.tokens == ["icons", "rename"])
    }

    @Test func aDropOnAnUnknownTargetChangesNothing() {
        let stored = StoredLayout(["icons", "rename"])
        stored.layout.drop(GlassBarHover(dragged: "info", target: "nowhere", placement: .before))
        #expect(stored.layout.tokens == ["icons", "rename"])
    }

    @Test func newSpacesGetNamesNoOtherSpaceHas() {
        let stored = StoredLayout(["icons", "space-1", "rename"])
        for _ in 0..<3 {
            stored.layout.drop(
                GlassBarHover(dragged: ToolbarLayout.spaceToken, target: "rename", placement: .before))
            stored.layout.drop(GlassBarHover(dragged: "trash", target: "rename", placement: .after))
        }
        let spaces = stored.layout.tokens.filter(ToolbarLayout.isSpace)
        #expect(Set(spaces).count == spaces.count)
    }
}
