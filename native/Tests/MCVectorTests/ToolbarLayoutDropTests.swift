// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import GlassKit
import Testing

@testable import MCVector

@Suite("Files toolbar drops")
struct ToolbarLayoutDropTests {
    @MainActor private func layout(_ tokens: [String]) -> (ToolbarLayout, String) {
        let key = "test.files.toolbar.drop.\(UUID().uuidString)"
        UserDefaults.standard.set(tokens, forKey: key)
        return (ToolbarLayout(key: key), key)
    }

    @Test @MainActor func beforeTheFirstButtonOfAGroupJoinsIt() {
        let (layout, key) = layout(["icons", "space-1", "rename", "trash"])
        defer { UserDefaults.standard.removeObject(forKey: key) }

        layout.drop(GlassBarHover(dragged: "info", target: "rename", placement: .before))

        #expect(layout.tokens == ["icons", "space-1", "info", "rename", "trash"])
    }

    @Test @MainActor func afterTheLastButtonOfAGroupJoinsIt() {
        let (layout, key) = layout(["rename", "trash", "space-1", "icons"])
        defer { UserDefaults.standard.removeObject(forKey: key) }

        layout.drop(GlassBarHover(dragged: "info", target: "trash", placement: .after))

        #expect(layout.tokens == ["rename", "trash", "info", "space-1", "icons"])
    }

    @Test @MainActor func theSidesOfASpaceJoinTheGroupsBesideIt() {
        let (layout, key) = layout(["icons", "space-1", "rename"])
        defer { UserDefaults.standard.removeObject(forKey: key) }

        layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .before))
        #expect(layout.tokens == ["icons", "info", "space-1", "rename"])

        layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .after))
        #expect(layout.tokens == ["icons", "space-1", "info", "rename"])
    }

    @Test @MainActor func theMiddleOfASpaceMakesAGroupOfItsOwn() {
        let (layout, key) = layout(["icons", "space-1", "rename"])
        defer { UserDefaults.standard.removeObject(forKey: key) }

        layout.drop(GlassBarHover(dragged: "info", target: "space-1", placement: .alone))

        #expect(ToolbarLayout.groups(of: layout.tokens) == [["icons"], ["info"], ["rename"]])
    }
}
