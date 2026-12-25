// SPDX-License-Identifier: MIT

import Darwin
import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemPathTests {
    @Test
    func parsesOnlySafeRelativeComponentsAndPreservesWhitespace() throws {
        #expect(try LocalPath.parse("").isEmpty)
        #expect(try LocalPath.parse("folder/leaf/") == ["folder", "leaf"])
        #expect(try LocalPath.parse("folder/leaf ") == ["folder", "leaf "])
        #expect(try LocalPath.parse("folder/\u{301}leaf") == ["folder", "\u{301}leaf"])

        for path in [
            "/outside",
            "C:outside",
            "folder//leaf",
            "folder/./leaf",
            "folder/../leaf",
            "folder\\leaf",
            "folder/\u{0000}leaf",
            "/\u{301}escape",
            "x\\\u{301}",
        ] {
            #expect(throws: FilesError.self) { try LocalPath.parse(path) }
        }
    }

    @Test
    func trimsAndValidatesNamesByUtf8ByteLength() throws {
        #expect(try LocalName.validate("  server  ") == "server")
        #expect(try LocalName.validate(String(repeating: "界", count: 85)).utf8.count == 255)

        for name in [
            "",
            "   ",
            ".",
            "..",
            String(repeating: "界", count: 86),
            "bad/name",
            "bad\\name",
            "bad:name",
            "bad\u{0000}name",
            "x/\u{301}",
        ] {
            #expect(throws: FilesError.self) { try LocalName.validate(name) }
        }
    }

    @Test
    func preservesTheSuffixWhenNumberingAName() throws {
        #expect(try LocalName.numbered(base: "item copy", suffix: ".txt", number: 1) == "item copy.txt")
        #expect(try LocalName.numbered(base: "item copy", suffix: ".txt", number: 2) == "item copy 2.txt")
    }

    @Test
    func resolvesRootAliasAndExistingOrMissingFinalUrls() throws {
        let root = try TestDirectory.make("path-root")
        let alias = root.deletingLastPathComponent().appendingPathComponent("alias-\(UUID().uuidString)")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
        defer { try? FileManager.default.removeItem(at: alias) }

        let paths = try LocalFileSystemPath(root: alias)
        #expect(paths.rootURL.path == root.resolvingSymlinksInPath().standardizedFileURL.path)
        #expect(try paths.url("") == paths.rootURL)
        #expect(try paths.url("not-created yet")?.lastPathComponent == "not-created yet")

        try TestDirectory.write("data", to: "existing", in: root)
        #expect(try paths.url("existing")?.lastPathComponent == "existing")
        #expect(throws: FilesError.self) { try paths.url("missing/child") }
    }

    @Test
    func refusesAReplacedRootAtItsResolvedAddress() throws {
        let parent = try TestDirectory.make()
        let root = parent.appendingPathComponent("root", isDirectory: true)
        let moved = parent.appendingPathComponent("moved", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        let files = try LocalFileSystem(root: root)
        try FileManager.default.moveItem(at: root, to: moved)
        try FileManager.default.createSymbolicLink(at: root, withDestinationURL: moved)
        #expect(throws: FilesError.self) { try files.localURL("") }
    }

    @Test
    func directoryOperationsUseNoFollowDescriptorsAndExclusiveCreation() throws {
        let root = try TestDirectory.make("path-ops")
        let paths = try LocalFileSystemPath(root: root)
        let directory = try paths.directory("")
        let child = try directory.mkdir("child")
        let file = try child.createFile("item")
        defer { Darwin.close(file) }
        #expect(try child.stat("item")?.isRegularFile == true)
        let readDescriptor = try child.openFileReadOnly("item")
        defer { Darwin.close(readDescriptor) }
        #expect(readDescriptor >= 0)

        #expect(throws: FilesError.self) { try child.createFile("item") }
        let occupied = try directory.createFile("occupied")
        Darwin.close(occupied)
        #expect(throws: FilesError.self) {
            try directory.renameExclusive("child", to: directory, destinationName: "occupied")
        }

        let outside = try TestDirectory.make("path-outside")
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: outside
        )
        #expect(throws: FilesError.self) { try paths.directory("link") }
        #expect(throws: FilesError.self) { try directory.openFileReadOnly("link") }
        #expect(throws: FilesError.self) { try directory.openDirectory("link") }
    }

    @Test
    func directoryEntriesUseFreshCursorsAndExposeStatFailures() throws {
        let root = try TestDirectory.make("path-entries")
        try TestDirectory.write("data", to: "visible", in: root)
        try TestDirectory.write("hidden", to: ".hidden", in: root)
        let directory = try LocalFileSystemPath(root: root).directory("")

        var first: [String] = []
        try directory.entries { entry in
            #expect(entry.metadata != nil)
            first.append(entry.name)
        }
        var second: [String] = []
        try directory.entries { entry in second.append(entry.name) }

        #expect(Set(first) == Set(["visible", ".hidden"]))
        #expect(Set(second) == Set(first))
    }

    @Test
    func recursiveRemovalUnlinksNestedLinksWithoutFollowingThem() throws {
        let root = try TestDirectory.make("path-remove")
        let outside = try TestDirectory.make("path-remove-outside")
        let preserved = try TestDirectory.write("keep", to: "preserved", in: outside)
        try TestDirectory.write("data", to: "tree/leaf", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("tree/link"),
            withDestinationURL: outside
        )
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("top-link"),
            withDestinationURL: outside
        )
        let directory = try LocalFileSystemPath(root: root).directory("")

        #expect(throws: FilesError.self) { try directory.removeTree("top-link") }
        try directory.removeTree("tree")
        #expect(try directory.stat("tree") == nil)
        #expect(FileManager.default.fileExists(atPath: preserved.path))
        try directory.removeTree("top-link", allowTopLevelLink: true)
        #expect(try directory.stat("top-link") == nil)
        #expect(FileManager.default.fileExists(atPath: preserved.path))
    }

    @Test
    func externalEntriesRejectLinksAndSpecialFiles() throws {
        let root = try TestDirectory.make("path-external")
        let regular = try TestDirectory.write("data", to: "regular", in: root)
        let outside = try TestDirectory.make("path-external-outside")
        let fifo = root.appendingPathComponent("fifo")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: outside
        )

        let entry = try LocalFileSystemPath.externalEntry(regular)
        #expect(entry.metadata.isRegularFile)
        #expect(entry.name == "regular")
        #expect(throws: FilesError.self) {
            try LocalFileSystemPath.externalEntry(root.appendingPathComponent("link"))
        }
        #expect(throws: FilesError.self) { try LocalFileSystemPath.externalEntry(fifo) }
        #expect(throws: FilesError.self) {
            try LocalFileSystemPath.externalEntry(root.appendingPathComponent("link/child"))
        }
    }
}
