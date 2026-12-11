// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVectorAssistant

struct PluginReferenceTests {
    @Test func idsRoundTripThroughTheCoreProject() throws {
        let modrinth = PluginReference(project: .modrinth(projectId: "AANobbMI"))
        #expect(modrinth.id == "modrinth:AANobbMI")
        #expect(modrinth.project == .modrinth(projectId: "AANobbMI"))
        let hangar = PluginReference(project: .hangar(owner: "Owner", slug: "Plug"))
        #expect(hangar.id == "hangar:Owner/Plug")
        #expect(try PluginReference.parse(id: hangar.id, source: nil) == hangar)
        let spigot = PluginReference(project: .spiget(resourceId: 9089))
        #expect(spigot.id == "spigot:9089")
        #expect(try PluginReference.parse(id: spigot.id, source: nil).project == .spiget(resourceId: 9089))
    }

    @Test func bareIdsNeedASourceAndSourcesMustAgree() throws {
        #expect(
            try PluginReference.parse(id: "AANobbMI", source: "Modrinth")
                == PluginReference(source: .modrinth, key: "AANobbMI"))
        #expect(try PluginReference.parse(id: "12", source: "spigotmc").source == .spigot)
        #expect(throws: ToolArgumentError.self) { try PluginReference.parse(id: "AANobbMI", source: nil) }
        #expect(throws: ToolArgumentError.self) { try PluginReference.parse(id: "hangar:a/b", source: "modrinth") }
        #expect(throws: ToolArgumentError.self) { try PluginReference.parse(id: "x", source: "curseforge") }
    }

    @Test func malformedKeysAreRefused() {
        for (id, source) in [
            ("hangar:onlyowner", nil), ("spigot:abc", nil), ("modrinth:a/b", nil), ("modrinth:bad id", nil),
            ("modrinth:", nil),
        ] as [(String, String?)] {
            #expect(throws: ToolArgumentError.self, "\(id)") { try PluginReference.parse(id: id, source: source) }
        }
    }

    @Test func sourceNamesMapToTheCore() {
        for name in PluginSourceName.allCases { #expect(PluginSourceName(core: name.core) == name) }
        #expect(PluginSourceName(argument: " SPIGET ") == .spigot)
        #expect(PluginSourceName.spigot.displayName == "SpigotMC")
    }

    @Test func theRecordCacheKeepsTheNewestRecords() async {
        let cache = PluginRecordCache(limit: 2)
        for index in 1...3 {
            await cache.store(pluginRecord(project: .modrinth(projectId: "p\(index)"), name: "Plugin \(index)"))
        }
        #expect(await cache.record(for: PluginReference(source: .modrinth, key: "p1")) == nil)
        #expect(await cache.record(for: PluginReference(source: .modrinth, key: "p3"))?.name == "Plugin 3")
    }
}
