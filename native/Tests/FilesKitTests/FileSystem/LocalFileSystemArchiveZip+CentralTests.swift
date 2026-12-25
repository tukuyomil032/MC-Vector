// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveZipCentralTests {
    @Test(arguments: [false, true])
    func parsesClassicZipAndZip64WithImplicitDirectories(_ zip64: Bool) throws {
        let root = try TestDirectory.make("archive-directory")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make(
            [
                .init(name: "folder/カ\u{3099}.txt", data: Data("data".utf8)),
                .init(name: "空/"),
            ], zip64: zip64
        ).write(to: url)
        let paths = try LocalFileSystemArchiveZip.read(url, limits: .init(), check: {})
        #expect(paths == ["folder": .directory, "folder/ガ.txt": .file(4), "空": .directory])
    }

    @Test
    func rejectsExtremeZip64LocalOffset() throws {
        let root = try TestDirectory.make("archive-zip64-offset")
        let url = root.appendingPathComponent("data.zip")
        var bytes = ArchiveZipFixture.make([.init(name: "a")], zip64: true)
        let centralStart = 30 + 1 + 4 + 16
        let zip64Offset = centralStart + 46 + 1 + 4 + 16
        bytes.replaceSubrange(zip64Offset..<(zip64Offset + 8), with: Array(repeating: 0xff, count: 8))
        try bytes.write(to: url)
        expectInvalidArchive(url)
    }
}
