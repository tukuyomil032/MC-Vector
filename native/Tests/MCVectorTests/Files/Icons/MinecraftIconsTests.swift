// SPDX-License-Identifier: GPL-3.0-or-later

import AppKit
import FilesKit
import Testing

@testable import MCVector

@Suite("MinecraftIcons")
@MainActor
struct MinecraftIconsTests {
    @Test func everyFolderAliasUsesItsAppIcon() {
        for (name, icon) in MinecraftIcons.folders {
            #expect(MinecraftIcons.resolver.resolvedName(for: name, isDirectory: true) == icon)
        }
    }

    @Test func everyExtensionAliasUsesItsAppIcon() {
        for (extensionName, icon) in MinecraftIcons.extensions {
            #expect(MinecraftIcons.resolver.resolvedName(for: "sample.\(extensionName)", isDirectory: false) == icon)
        }
    }

    @Test func commonFileTypesFallBackToFilesKitIcons() {
        #expect(MinecraftIcons.resolver.resolvedName(for: "server.properties", isDirectory: false) == "settings")
        #expect(MinecraftIcons.resolver.resolvedName(for: "session.lock", isDirectory: false) == "lock")
    }

    @Test @MainActor func minecraftDataAndLockFilesShareAGroup() {
        let kind = MinecraftIcons.kind
        for name in ["level.dat", "R.0.0.MCA", "a.nbt", "pack.mcmeta", "session.lock"] {
            #expect(kind.matches(Fixtures.row(name)), "\(name)")
        }
        for name in ["paper.yml", "world", "backup.zip"] {
            #expect(!kind.matches(Fixtures.row(name)), "\(name)")
        }
        #expect(!kind.matches(Fixtures.row("region.mca", directory: true)))
        #expect(kind.title() == L10n.t("native.files.group.minecraft"))
    }

    @Test func everyNamedAppIconExistsAndIsReadable() throws {
        let directory = TestDirectory.nativeDirectory.appendingPathComponent("Resources/MaterialIcons")
        let names = Set(MinecraftIcons.folders.values).union(MinecraftIcons.extensions.values)
        for name in names {
            let url = directory.appendingPathComponent("\(name).svg")
            #expect(FileManager.default.fileExists(atPath: url.path), "\(name)")
            #expect(try NSImage(contentsOf: url) != nil, "\(name)")
        }
    }
}
