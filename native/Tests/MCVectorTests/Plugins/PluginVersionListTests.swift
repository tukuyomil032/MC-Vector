// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

struct PluginVersionListTests {
    private func choice(_ id: String, compatible: Bool) -> PluginVersionChoice {
        PluginVersionChoice(id: id, name: id, gameVersions: [], loaders: [], published: nil, isCompatible: compatible)
    }

    @Test func anExactOrWildcardMinecraftVersionFits() {
        #expect(PluginVersionChoice.supports(["1.21.4"], serverVersion: "1.21.4"))
        #expect(PluginVersionChoice.supports(["1.21.x"], serverVersion: "1.21.4"))
        #expect(PluginVersionChoice.supports(["1.21.x"], serverVersion: "1.21"))
        #expect(!PluginVersionChoice.supports(["1.21.x"], serverVersion: "1.2"))
        #expect(!PluginVersionChoice.supports(["1.20.6"], serverVersion: "1.21.4"))
        #expect(PluginVersionChoice.supports([], serverVersion: "1.21.4"))
    }

    @Test func paperRunsSpigotAndBukkitPluginsButSpigotDoesNotRunPaperOnes() {
        #expect(PluginVersionChoice.runs(on: "Paper", loaders: ["bukkit"]))
        #expect(PluginVersionChoice.runs(on: "purpur", loaders: ["paper"]))
        #expect(!PluginVersionChoice.runs(on: "spigot", loaders: ["paper"]))
        #expect(!PluginVersionChoice.runs(on: "paper", loaders: ["velocity"]))
        #expect(PluginVersionChoice.runs(on: "paper", loaders: []))
    }

    @Test func aChoiceFitsOnlyWhenBothVersionAndSoftwareFit() {
        let fits = PluginVersionChoice(
            id: "a", name: "a", gameVersions: ["1.21.4"], loaders: ["paper"], published: nil,
            serverVersion: "1.21.4", serverSoftware: "paper")
        let wrongSoftware = PluginVersionChoice(
            id: "b", name: "b", gameVersions: ["1.21.4"], loaders: ["velocity"], published: nil,
            serverVersion: "1.21.4", serverSoftware: "paper")
        #expect(fits.isCompatible)
        #expect(!wrongSoftware.isCompatible)
    }

    @Test func longVersionListsShowTheirRange() {
        #expect(PluginVersionChoice.rangeText(["1.21", "1.20.6"]) == "1.20.6, 1.21")
        #expect(PluginVersionChoice.rangeText(["1.21.4", "1.9", "1.20.1", "1.10"]) == "1.9–1.21.4")
        #expect(PluginVersionChoice.rangeText([]) == "")
    }

    @Test func versionsSortByNumberNotText() {
        #expect(PluginVersionChoice.compare("1.9", "1.10"))
        #expect(!PluginVersionChoice.compare("1.21", "1.20.6"))
        #expect(PluginVersionChoice.compare("1.21", "1.21.1"))
    }

    @Test func theRequestedVersionIsPickedFirstThenTheNewestThatFits() {
        let list = [choice("new", compatible: false), choice("mid", compatible: true), choice("old", compatible: true)]
        #expect(PluginVersionChoice.defaultSelection(in: list, preferred: "old") == "old")
        #expect(PluginVersionChoice.defaultSelection(in: list, preferred: "missing") == "mid")
        #expect(PluginVersionChoice.defaultSelection(in: list, preferred: nil) == "mid")
        let noneFit = [choice("x", compatible: false), choice("y", compatible: false)]
        #expect(PluginVersionChoice.defaultSelection(in: noneFit, preferred: nil) == "x")
        #expect(PluginVersionChoice.defaultSelection(in: [], preferred: nil) == nil)
    }
}
