// SPDX-License-Identifier: MIT

import Darwin
import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemCopyTests {
    @Test
    func duplicateCopiesFilesFoldersAndDotfilesWithFinderNames() async throws {
        let root = try TestDirectory.make("duplicate")
        try TestDirectory.write("original", to: "notes.txt", in: root)
        try TestDirectory.write("hidden", to: ".env", in: root)
        try TestDirectory.write("nested", to: "folder/deep/item", in: root)
        let fileSystem = try LocalFileSystem(root: root)

        let names = try await fileSystem.duplicate(["notes.txt", ".env", "folder"], in: "")
        #expect(names == ["notes copy.txt", ".env copy", "folder copy"])
        #expect(try String(contentsOf: root.appendingPathComponent("notes copy.txt"), encoding: .utf8) == "original")
        #expect(try String(contentsOf: root.appendingPathComponent(".env copy"), encoding: .utf8) == "hidden")
        #expect(
            try String(
                contentsOf: root.appendingPathComponent("folder copy/deep/item"),
                encoding: .utf8
            ) == "nested"
        )
        #expect(try String(contentsOf: root.appendingPathComponent("notes.txt"), encoding: .utf8) == "original")
    }

    @Test
    func duplicateSkipsEveryOccupiedNameAndKeepsEarlierResults() async throws {
        let root = try TestDirectory.make("duplicate-collisions")
        try TestDirectory.write("source", to: "item.txt", in: root)
        try TestDirectory.write("occupied", to: "item copy.txt", in: root)
        try TestDirectory.write("occupied", to: "item copy 2.txt", in: root)
        let fileSystem = try LocalFileSystem(root: root)

        let names = try await fileSystem.duplicate(["item.txt", "item.txt"], in: "")
        #expect(names == ["item copy 3.txt", "item copy 4.txt"])
        #expect(try String(contentsOf: root.appendingPathComponent("item copy.txt"), encoding: .utf8) == "occupied")
        #expect(try String(contentsOf: root.appendingPathComponent("item copy 2.txt"), encoding: .utf8) == "occupied")
        #expect(await errorCode { try await fileSystem.duplicate(["item.txt", "missing.txt"], in: "") } == .notFound)
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("item copy 5.txt").path))
        #expect(try await fileSystem.list("").allSatisfy { !$0.isHidden })
    }

    @Test
    func duplicateRejectsLinksAndSpecialEntriesWithoutLeavingStaging() async throws {
        let root = try TestDirectory.make("duplicate-links")
        try TestDirectory.write("outside", to: "target", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: root.appendingPathComponent("target")
        )
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("nested"),
            withIntermediateDirectories: false
        )
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("nested/link"),
            withDestinationURL: root.appendingPathComponent("target")
        )
        let fileSystem = try LocalFileSystem(root: root)

        #expect(await errorCode { try await fileSystem.duplicate(["link"], in: "") } == .unsafePath)
        #expect(await errorCode { try await fileSystem.duplicate(["nested"], in: "") } == .unsafePath)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: root.path).sorted() == ["link", "nested", "target"])
    }

    @Test
    func importCopiesSelectedTreesAndNeverReplacesExistingEntries() async throws {
        let managed = try TestDirectory.make("import-managed")
        let source = try TestDirectory.make("import-source")
        try TestDirectory.write("jar", to: "plugin.jar", in: source)
        try TestDirectory.write("level", to: "world/level.dat", in: source)
        try TestDirectory.write("existing", to: "plugin.jar", in: managed)
        let fileSystem = try LocalFileSystem(root: managed)

        #expect(
            await errorCode {
                try await fileSystem.importItems(
                    [source.appendingPathComponent("plugin.jar")],
                    to: ""
                )
            } == .alreadyExists
        )
        try await fileSystem.importItems(
            [source.appendingPathComponent("world")],
            to: ""
        )
        #expect(try String(contentsOf: managed.appendingPathComponent("world/level.dat"), encoding: .utf8) == "level")
        #expect(try String(contentsOf: managed.appendingPathComponent("plugin.jar"), encoding: .utf8) == "existing")
        #expect(try FileManager.default.contentsOfDirectory(atPath: managed.path).sorted() == ["plugin.jar", "world"])
    }

    @Test
    func importRejectsLinksAtSourceAndNestedLevelsAndCleansStaging() async throws {
        let managed = try TestDirectory.make("import-link-managed")
        let source = try TestDirectory.make("import-link-source")
        try TestDirectory.write("outside", to: "outside.txt", in: source)
        try FileManager.default.createSymbolicLink(
            at: source.appendingPathComponent("top-link"),
            withDestinationURL: source.appendingPathComponent("outside.txt")
        )
        try TestDirectory.write("nested", to: "tree/good.txt", in: source)
        try FileManager.default.createSymbolicLink(
            at: source.appendingPathComponent("tree/link"),
            withDestinationURL: source.appendingPathComponent("outside.txt")
        )
        let fileSystem = try LocalFileSystem(root: managed)

        #expect(
            await errorCode {
                try await fileSystem.importItems([source.appendingPathComponent("top-link")], to: "")
            } == .unsafePath
        )
        #expect(
            await errorCode {
                try await fileSystem.importItems([source.appendingPathComponent("tree")], to: "")
            } == .unsafePath
        )
        #expect(try FileManager.default.contentsOfDirectory(atPath: managed.path).isEmpty)
    }

    @Test
    func importRejectsSymbolicLinkSourceParentsAndFoldersContainingDestination() async throws {
        let managed = try TestDirectory.make("import-parent-managed")
        let external = try TestDirectory.make("import-parent-source")
        let linkedParent = try TestDirectory.make("import-parent-link")
        try TestDirectory.write("file", to: "item.txt", in: external)
        try FileManager.default.createSymbolicLink(
            at: linkedParent.appendingPathComponent("alias"),
            withDestinationURL: external)
        try FileManager.default.createDirectory(
            at: managed.appendingPathComponent("tree/inside"),
            withIntermediateDirectories: true)
        let fileSystem = try LocalFileSystem(root: managed)

        #expect(
            await errorCode {
                try await fileSystem.importItems(
                    [linkedParent.appendingPathComponent("alias/item.txt")],
                    to: ""
                )
            } == .unsafePath
        )
        #expect(
            await errorCode {
                try await fileSystem.importItems([managed.appendingPathComponent("tree")], to: "tree/inside")
            } == .invalidSource
        )
        #expect(try FileManager.default.contentsOfDirectory(atPath: managed.path).sorted() == ["tree"])
    }

    @Test
    func importRejectsSpecialFilesAndUnsafeNames() async throws {
        let managed = try TestDirectory.make("import-special-managed")
        let source = try TestDirectory.make("import-special-source")
        let fifo = source.appendingPathComponent("pipe")
        let unsafe = try TestDirectory.write("bad", to: "bad:name", in: source)
        #expect(mkfifo(fifo.path, 0o600) == 0)
        let fileSystem = try LocalFileSystem(root: managed)

        #expect(await errorCode { try await fileSystem.importItems([fifo], to: "") } == .invalidSource)
        #expect(await errorCode { try await fileSystem.importItems([unsafe], to: "") } == .invalidName)
        #expect(try FileManager.default.contentsOfDirectory(atPath: managed.path).isEmpty)
    }

    @Test
    func eachLoweredImportLimitRejectsBeforeCommit() async throws {
        let source = try TestDirectory.make("import-limits-source")
        let oneByte = try TestDirectory.write("x", to: "one", in: source)
        let twoBytes = try TestDirectory.write("xx", to: "two", in: source)
        _ = try TestDirectory.write("x", to: "tree/nested/file", in: source)
        _ = try TestDirectory.write("y", to: "tree/nested/file2", in: source)
        let tree = source.appendingPathComponent("tree", isDirectory: true)
        let cases: [(LocalFileSystem.Limits, [URL])] = [
            (LocalFileSystem.Limits(maxImportTopLevelEntries: 0), [oneByte]),
            (LocalFileSystem.Limits(maxImportFiles: 1), [source.appendingPathComponent("tree")]),
            (LocalFileSystem.Limits(maxImportTotalBytes: 1), [oneByte, twoBytes]),
            (LocalFileSystem.Limits(maxImportSingleFileBytes: 1), [twoBytes]),
            (LocalFileSystem.Limits(maxImportDepth: 1), [tree]),
        ]

        for (limits, sources) in cases {
            let destination = try TestDirectory.make("import-limits-case")
            let fileSystem = try LocalFileSystem(root: destination, limits: limits)
            #expect(await errorCode { try await fileSystem.importItems(sources, to: "") } == .tooLarge)
            #expect(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
        }

        let timed = try TestDirectory.make("import-timeout")
        let timedFileSystem = try LocalFileSystem(root: timed, limits: LocalFileSystem.Limits(importDuration: .zero))
        #expect(await errorCode { try await timedFileSystem.importItems([oneByte], to: "") } == .timedOut)
        #expect(try FileManager.default.contentsOfDirectory(atPath: timed.path).isEmpty)
    }

    @Test
    func canceledImportStopsBeforeCreatingStaging() async throws {
        let managed = try TestDirectory.make("import-cancel-managed")
        let source = try TestDirectory.make("import-cancel-source")
        let item = try TestDirectory.write("x", to: "item", in: source)
        let fileSystem = try LocalFileSystem(root: managed)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await fileSystem.importItems([item], to: "")
        }

        #expect(await errorCode { try await task.value } == .cancelled)
        #expect(try FileManager.default.contentsOfDirectory(atPath: managed.path).isEmpty)
    }

    @Test
    func duplicateNameAttemptLimitIsConfigurable() async throws {
        let root = try TestDirectory.make("duplicate-limit")
        try TestDirectory.write("source", to: "item.txt", in: root)
        try TestDirectory.write("occupied", to: "item copy.txt", in: root)
        let fileSystem = try LocalFileSystem(root: root, limits: LocalFileSystem.Limits(maxDuplicateNameAttempts: 1))

        #expect(await errorCode { try await fileSystem.duplicate(["item.txt"], in: "") } == .alreadyExists)
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
                == ["item copy.txt", "item.txt"]
        )
    }

    @Test
    func commitCollisionRollsEarlierItemsBackIntoStaging() throws {
        let managed = try TestDirectory.make("import-rollback")
        let fileSystem = try LocalFileSystem(root: managed)
        let destination = try fileSystem.directory("")
        let staging = try destination.mkdir(".stage", mode: 0o700)
        defer { try? destination.removeTree(".stage", allowTopLevelLink: true) }
        try TestDirectory.write("first", to: ".stage/a.txt", in: managed)
        try TestDirectory.write("staged", to: ".stage/b.txt", in: managed)
        try TestDirectory.write("existing", to: "b.txt", in: managed)
        let budget = LocalCopyBudget(limits: fileSystem.limits)
        let cancellation = LocalCancellation()
        var preserved = false

        do {
            try commitImport(
                ["a.txt", "b.txt"], from: staging, to: destination,
                cancellation: cancellation, budget: budget
            ) { preserved = $0 }
            Issue.record("Expected the second commit to collide")
        } catch let error as FilesError {
            #expect(error.code == .alreadyExists)
        }
        #expect(!preserved)
        #expect(try destination.stat("a.txt").map(\.inode) == nil)
        #expect(try staging.stat("a.txt")?.isRegularFile == true)
        #expect(try String(contentsOf: managed.appendingPathComponent("b.txt"), encoding: .utf8) == "existing")
        #expect(try String(contentsOf: managed.appendingPathComponent(".stage/a.txt"), encoding: .utf8) == "first")
    }

    @Test(arguments: ["が.txt", "か\u{3099}.txt"])
    func importsAndDuplicatesJapaneseNames(_ name: String) async throws {
        let managed = try TestDirectory.make("import-unicode-managed")
        let source = try TestDirectory.make("import-unicode-source")
        let file = try TestDirectory.write("Japanese name", to: name, in: source)
        let fileSystem = try LocalFileSystem(root: managed)

        try await fileSystem.importItems([file], to: "")
        #expect(try await fileSystem.list("").map(\.name) == [name])
        let duplicated = try await fileSystem.duplicate([name], in: "")
        let copy = try #require(duplicated.first)
        #expect(copy == "が copy.txt")
        let copied = try #require(try fileSystem.localURL(copy))
        #expect(try String(contentsOf: copied, encoding: .utf8) == "Japanese name")
    }

}

private func errorCode<T>(_ operation: () async throws -> T) async -> FilesError.Code? {
    do {
        _ = try await operation()
        return nil
    } catch let error as FilesError {
        return error.code
    } catch {
        return nil
    }
}
