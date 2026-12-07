// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

struct GlassBreadcrumbBarTests {
    @Test func aCrumbKeepsItsIdentityGoingDeeper() {
        // The bar's crumbs stay put while new ones push in after them.
        let before = CrumbSlot(depth: 1, path: ["server", "plugins"])
        let after = CrumbSlot(depth: 1, path: ["server", "plugins", "Essentials"])
        #expect(before.id == after.id)
        #expect(before.depth == 1)
    }

    @Test func anotherBranchIsANewCrumb() {
        // Same depth and title under another parent: it comes in fresh.
        let plugins = CrumbSlot(depth: 2, path: ["server", "plugins", "data"])
        let world = CrumbSlot(depth: 2, path: ["server", "world", "data"])
        #expect(plugins.id != world.id)
    }

    @Test func everyLookHasAName() {
        #expect(GlassBreadcrumbLook.allCases.map(\.rawValue) == ["glass", "plain"])
    }
}
