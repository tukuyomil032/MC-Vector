// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveZipEntriesTests {
    @Test(arguments: [
        ["a", "a/b"], ["a/b", "a"], ["FILE", "file"], ["A/b", "a/c"], ["ガ", "カ\u{3099}"],
        ["ガ/one", "カ\u{3099}/two"],
        ["nested\\file"], ["control\u{0007}"], ["C:/outside"], ["folder//file"],
    ])
    func rejectsForbiddenPaths(_ names: [String]) throws {
        let root = try TestDirectory.make("archive-paths")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make(names.map { .init(name: $0) }).write(to: url)
        expectInvalidArchive(url)
    }

    @Test
    func rejectsSpecialFiles() throws {
        let root = try TestDirectory.make("archive-special")
        let url = root.appendingPathComponent("data.zip")
        try ArchiveZipFixture.make([.init(name: "pipe", unixMode: 0o010600)]).write(to: url)
        expectInvalidArchive(url)
    }
}
