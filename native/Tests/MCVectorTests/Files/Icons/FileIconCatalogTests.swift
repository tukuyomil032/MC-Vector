// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FileIconCatalog")
struct FileIconCatalogTests {
    @Test func everyMinecraftFolderAliasUsesItsDedicatedIcon() {
        for (name, icon) in FileIconCatalog.minecraftFolders {
            #expect(FileIconCatalog.iconName(for: name, isDirectory: true) == icon)
        }
    }

    @Test func everyMaterialFolderAliasUsesItsFolderIcon() {
        for (name, icon) in FileIconCatalog.folders {
            #expect(FileIconCatalog.iconName(for: name, isDirectory: true) == icon)
        }
    }

    @Test func everyFileNameAndExtensionAliasUsesItsIcon() {
        for (name, icon) in FileIconCatalog.files {
            #expect(FileIconCatalog.iconName(for: name, isDirectory: false) == icon)
        }
        for (extensionName, icon) in FileIconCatalog.extensions {
            #expect(FileIconCatalog.iconName(for: "sample.\(extensionName)", isDirectory: false) == icon)
        }
    }

    @Test func lookupIsCaseInsensitiveAndUsesWholeFileNamesBeforeExtensions() {
        #expect(FileIconCatalog.iconName(for: "WORLD_NETHER", isDirectory: true) == "mcv-folder-world-nether")
        #expect(FileIconCatalog.iconName(for: "PLUGINS", isDirectory: true) == "folder-plugin")
        #expect(FileIconCatalog.iconName(for: "PACKAGE.JSON", isDirectory: false) == "nodejs")
        #expect(FileIconCatalog.iconName(for: "server.PROPERTIES", isDirectory: false) == "settings")
    }

    @Test func directoryAndFileFallbacksStaySeparate() {
        #expect(FileIconCatalog.iconName(for: "unknown", isDirectory: true) == FileIconCatalog.plainFolder)
        #expect(FileIconCatalog.iconName(for: "unknown", isDirectory: false) == FileIconCatalog.plainFile)
        #expect(FileIconCatalog.iconName(for: "archive.unrecognized", isDirectory: false) == FileIconCatalog.plainFile)
        #expect(FileIconCatalog.iconName(for: "world", isDirectory: false) != "mcv-folder-world")
    }
}
