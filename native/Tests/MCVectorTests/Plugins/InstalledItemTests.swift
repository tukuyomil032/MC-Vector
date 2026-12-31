// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

/// The rows of the installed list: which plugin each one stands for, and its known update status.
@Suite("InstalledItem")
@MainActor
struct InstalledItemTests {
    private func item(
        _ fileName: String, enabled: Bool = true, origin: PluginOrigin? = nil, update: PluginUpdateStatus = .local
    ) -> InstalledItem {
        InstalledItem(plugin: InstalledPlugin(fileName: fileName, enabled: enabled, origin: origin, update: update))
    }

    @Test func turningAPluginOffKeepsItsRow() {
        #expect(item("Chunky.jar").id == item("Chunky.jar.disabled", enabled: false).id)
        #expect(item("Chunky.JAR").id == item("Chunky.JAR.DISABLED", enabled: false).id)
        #expect(item("Chunky.jar").id != item("chunky.jar").id)
    }

    @Test func aFolderWithBothFilesHasTwoRows() {
        let both = InstalledItem.items([
            item("x.jar").plugin, item("x.jar.disabled", enabled: false).plugin,
            item("y.jar.disabled", enabled: false).plugin,
        ])
        #expect(both.map(\.id) == ["x.jar", "x.jar.disabled", "y.jar"])
    }

    @Test func aCheckAddsItsStatusOnlyToTheSameVersion() {
        func origin(_ version: String) -> PluginOrigin {
            PluginOrigin(project: .modrinth(projectId: "p"), version: version)
        }
        let update = PluginUpdateStatus.available(version: "3")
        let known = [
            item("kept.jar", origin: origin("1"), update: update),
            item("switched.jar", origin: origin("1"), update: update),
            item("replaced.jar", origin: origin("1"), update: update),
            item("removed.jar", origin: origin("1"), update: update),
        ]
        let folder = [
            item("kept.jar", origin: origin("1"), update: .unknown),
            item("switched.jar.disabled", enabled: false, origin: origin("1"), update: .unknown),
            item("replaced.jar", origin: origin("2"), update: .unknown),
            item("local.jar"),
        ]
        let merged = PluginsModel.adding(updatesOf: known, to: folder)
        #expect(merged.map(\.plugin.fileName) == folder.map(\.plugin.fileName))
        #expect(merged.map(\.plugin.update) == [update, update, .unknown, .local])
        #expect(!merged[1].plugin.enabled)
    }
}
