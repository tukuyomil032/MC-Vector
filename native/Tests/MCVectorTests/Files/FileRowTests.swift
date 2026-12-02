// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation
import MCVectorCore
import Testing

@testable import MCVector

@Suite("FileRow and FileKind")
struct FileRowTests {
    @Test func fileItemsMapTheirMetadataIntoRows() {
        let item = FileItem(
            name: "Plugins", isDirectory: true, size: 12_345, modified: 1_700_000_000, created: 1_699_000_000,
            childCount: 7)
        let row = FileRow(item)

        #expect(row.name == "Plugins")
        #expect(row.id == "Plugins")
        #expect(row.isDirectory)
        #expect(row.size == 12_345)
        #expect(row.modified == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(row.created == Date(timeIntervalSince1970: 1_699_000_000))
        #expect(row.childCount == 7)
    }

    @Test func fileRowsHandleMissingOptionalMetadataAndDerivedSortValues() {
        let file = Fixtures.row(".cache")
        let folder = Fixtures.row("plugins", directory: true)

        #expect(file.isHidden)
        #expect(!folder.isHidden)
        #expect(file.sortName == ".cache")
        #expect(Fixtures.row("Paper.YML").sortName == "paper.yml")
        #expect(file.created == nil)
        #expect(file.sortCreated == .distantPast)
        #expect(file.childCount == nil)
        #expect(file.sortChildCount == -1)
        #expect(Fixtures.row("plugins", directory: true, children: 0).sortChildCount == 0)
    }

    @Test func fileRowsHashAndCompareAllStoredMetadata() {
        let first = Fixtures.row("a.txt", size: 12, modified: 100, created: 50, children: nil)
        let same = Fixtures.row("a.txt", size: 12, modified: 100, created: 50, children: nil)
        let differentSize = Fixtures.row("a.txt", size: 13, modified: 100, created: 50, children: nil)

        #expect(first == same)
        #expect(Set([first, same, differentSize]).count == 2)
    }

    @Test func fileDragPayloadsOnlyDecodeMarkedStrings() {
        let payload = FileDrag.payload("server.properties")

        #expect(payload == "mcvector-file-entry:server.properties")
        #expect(FileDrag.name(from: payload) == "server.properties")
        #expect(FileDrag.name(from: "server.properties") == nil)
        #expect(FileDrag.name(from: "mcvector-file-entry:") == "")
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

    @Test func zipRecognitionOnlyAcceptsZipExtension() {
        #expect(FileKind.isZip("BACKUP.ZIP"))
        #expect(!FileKind.isZip("backup.tar.gz"))
        #expect(!FileKind.isZip("backup"))
    }

    @Test(arguments: [
        ("paper.jar", "doc.zipper"),
        ("backup.zip", "doc.zipper"),
        ("file.gz", "doc.zipper"),
        ("map.jpeg", "photo"),
        ("latest.log", "doc.text.magnifyingglass"),
        ("server.properties", "doc.badge.gearshape"),
        ("paper.yml", "doc.badge.gearshape"),
        ("launch.command", "terminal"),
        ("world.dat", "doc"),
        ("unknown.exe", "doc"),
        ("readme.txt", "doc.text"),
    ])
    func symbolsCoverKnownAndFallbackFileKinds(name: String, symbol: String) {
        #expect(FileKind.symbol(for: name) == symbol)
    }
}
