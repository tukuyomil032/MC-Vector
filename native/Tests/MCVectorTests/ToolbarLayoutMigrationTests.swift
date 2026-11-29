// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import Testing

@testable import MCVector

@Suite("Files toolbar layout migration")
struct ToolbarLayoutMigrationTests {
    @Test @MainActor func removesTheStoredEnclosingFolderToken() {
        let key = "test.files.toolbar.migration.\(UUID().uuidString)"
        let stored = ["back", "forward", "up", "space-1", "icons"]
        let expected = ["back", "forward", "space-1", "icons"]
        UserDefaults.standard.set(stored, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        let layout = ToolbarLayout(key: key)

        #expect(layout.tokens == expected)
        #expect(UserDefaults.standard.stringArray(forKey: key) == expected)
    }

    @Test @MainActor func addsTheFlexibleSpaceAfterBackAndForwardOnce() {
        let key = "test.files.toolbar.migration.\(UUID().uuidString)"
        UserDefaults.standard.set(["back", "forward", "space-1", "icons", "search"], forKey: key)
        defer {
            UserDefaults.standard.removeObject(forKey: key)
            UserDefaults.standard.removeObject(forKey: key + ".flexAdded")
        }

        let layout = ToolbarLayout(
            key: key, defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        #expect(layout.tokens == ["back", "forward", "flex", "icons"])

        layout.remove("flex")
        let reopened = ToolbarLayout(
            key: key, defaults: ToolbarLayout.finderDefaults, allItems: ToolbarLayout.finderItems)
        #expect(!reopened.tokens.contains("flex"))
    }

    @Test @MainActor func removesLeadingUpAndItsOrphanedSpace() {
        let key = "test.files.toolbar.migration.\(UUID().uuidString)"
        let stored = ["up", "space-1", "icons"]
        UserDefaults.standard.set(stored, forKey: key)
        defer { UserDefaults.standard.removeObject(forKey: key) }

        let layout = ToolbarLayout(key: key)

        #expect(layout.tokens == ["icons"])
        #expect(UserDefaults.standard.stringArray(forKey: key) == ["icons"])
    }
}
