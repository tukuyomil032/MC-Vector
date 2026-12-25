// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveZipLocalTests {
    @Test(arguments: [false, true])
    func parsesDataDescriptors(_ zip64: Bool) throws {
        let root = try TestDirectory.make("archive-descriptor")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make(
            [.init(name: "data", data: Data([1, 2, 3]), descriptor: true)], zip64: zip64
        ).write(to: url)
        let paths = try LocalFileSystemArchiveZip.read(url, limits: .init(), check: {})
        #expect(paths == ["data": .file(3)])
    }

    @Test
    func rejectsLocalHeaderDisagreement() throws {
        let root = try TestDirectory.make("archive-headers")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make([.init(name: "safe.txt", localName: "../x.txt")]).write(to: url)
        expectInvalidArchive(url)
    }
}
