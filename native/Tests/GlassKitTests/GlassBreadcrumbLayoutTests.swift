// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import GlassKit

struct GlassBreadcrumbLayoutTests {
    @Test func addingOneComponentGoesDeeper() {
        let change = GlassBreadcrumbChange(from: ["root"], to: ["root", "child"])

        #expect(change.kept == 1)
        #expect(change.entering == [1])
        #expect(change.leaving.isEmpty)
        #expect(change.direction == .deeper)
    }

    @Test func addingThreeComponentsGoesDeeper() {
        let change = GlassBreadcrumbChange(from: ["root"], to: ["root", "a", "b", "c"])

        #expect(change.kept == 1)
        #expect(change.entering == [1, 2, 3])
        #expect(change.leaving.isEmpty)
        #expect(change.direction == .deeper)
    }

    @Test func returningToRootGoesShallower() {
        let change = GlassBreadcrumbChange(from: ["root", "a", "b"], to: ["root"])

        #expect(change.kept == 1)
        #expect(change.entering.isEmpty)
        #expect(change.leaving == [1, 2])
        #expect(change.direction == .shallower)
    }

    @Test func changingSiblingPathGoesSideways() {
        let change = GlassBreadcrumbChange(from: ["a", "b", "c"], to: ["a", "x"])

        #expect(change.kept == 1)
        #expect(change.entering == [1])
        #expect(change.leaving == [1, 2])
        #expect(change.direction == .sideways)
    }

    @Test func identicalPathsHaveNoChange() {
        let change = GlassBreadcrumbChange(from: ["root", "child"], to: ["root", "child"])

        #expect(change.kept == 2)
        #expect(change.entering.isEmpty)
        #expect(change.leaving.isEmpty)
        #expect(change.direction == .none)
    }

    @Test func rootOnlyPathsAreEqual() {
        let change = GlassBreadcrumbChange(from: ["root"], to: ["root"])

        #expect(change.kept == 1)
        #expect(change.entering.isEmpty)
        #expect(change.leaving.isEmpty)
        #expect(change.direction == .none)
    }

    @Test func prefixIdentityIsStableAndDistinguishesSlashComponents() {
        let path = ["root", "folder", "file"]

        #expect(GlassBreadcrumbChange.crumbID(depth: 1, in: path) == "crumb:4:root6:folder")
        #expect(
            GlassBreadcrumbChange.crumbID(depth: 1, in: path)
                == GlassBreadcrumbChange.crumbID(depth: 1, in: ["root", "folder", "other"]))
        #expect(
            GlassBreadcrumbChange.crumbID(depth: 0, in: ["a/b"])
                != GlassBreadcrumbChange.crumbID(depth: 1, in: ["a", "b"]))
        #expect(
            GlassBreadcrumbChange.crumbID(depth: 1, in: ["parent-a", "shared"])
                != GlassBreadcrumbChange.crumbID(depth: 1, in: ["parent-b", "shared"]))
    }

    @Test func prefixIdentityClampsInvalidDepth() {
        #expect(GlassBreadcrumbChange.crumbID(depth: -1, in: ["root"]) == "crumb:4:root")
        #expect(GlassBreadcrumbChange.crumbID(depth: 20, in: ["root"]) == "crumb:4:root")
        #expect(GlassBreadcrumbChange.crumbID(depth: 0, in: []) == "crumb:")
    }

    @Test func enteringCrumbsUseTheLandingWaveAndInvalidIndicesHaveNoDelay() {
        #expect(GlassBreadcrumbChange.stagger(index: 0, among: 3) == 0)
        #expect(GlassBreadcrumbChange.stagger(index: 1, among: 3) == GlassTuning.landingWaveStep)
        #expect(GlassBreadcrumbChange.stagger(index: 2, among: 3) == 2 * GlassTuning.landingWaveStep)
        #expect(GlassBreadcrumbChange.stagger(index: -1, among: 3) == 0)
        #expect(GlassBreadcrumbChange.stagger(index: 3, among: 3) == 0)
        #expect(GlassBreadcrumbChange.stagger(index: 0, among: 0) == 0)
    }
}
