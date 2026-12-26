// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("FileKind")
struct FileKindTests {
    @Test func fileItemsMapTheirMetadataIntoRows() {
        let item = FileItem(
            name: "Plugins", isDirectory: true, size: 12_345, modified: 1_700_000_000, created: 1_699_000_000,
            childCount: 7)
        let row = FileEntry(item)

        #expect(row.name == "Plugins")
        #expect(row.id == "Plugins")
        #expect(row.isDirectory)
        #expect(row.size == 12_345)
        #expect(row.modified == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(row.created == Date(timeIntervalSince1970: 1_699_000_000))
        #expect(row.childCount == 7)
    }

    @Test(arguments: ["JAR", "zip", "png", "jpg", "jpeg", "gif", "ico", "exe", "dll", "class"])
    func binaryExtensionsAreCaseInsensitive(name: String) {
        #expect(FileKind.isBinary("server.\(name)"))
    }

    @Test(arguments: ["dat", "dat_old", "nbt", "schem", "schematic", "litematic"])
    func nbtExtensionsAreCaseInsensitive(fileExtension: String) {
        #expect(FileKind.isNbt("level.\(fileExtension.uppercased())"))
    }

    @Test func unknownAndTextExtensionsAreNotBinaryOrNbt() {
        for name in ["readme.txt", "image.webp", "server", ".dat", "world.dat.bak"] {
            #expect(!FileKind.isBinary(name), "\(name)")
            #expect(!FileKind.isNbt(name), "\(name)")
        }
    }

    @Test(arguments: [("world.dat", "doc"), ("r.0.0.MCA", "doc"), ("a.nbt", "doc"), ("a.yml", nil), ("dat", nil)])
    func onlyMinecraftsDataHasASymbolOfItsOwn(name: String, symbol: String?) {
        #expect(FileKind.symbol(for: name) == symbol)
    }
}
