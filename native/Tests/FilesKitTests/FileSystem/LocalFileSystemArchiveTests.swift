// SPDX-License-Identifier: MIT

import Darwin
import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveTests {
    @Test
    func singleArchiveAndExtractionSkipExistingNames() async throws {
        let root = try TestDirectory.make("archive-names")
        try TestDirectory.write("source", to: "-item.txt", in: root)
        try TestDirectory.write("occupied", to: "-item.txt.zip", in: root)
        try TestDirectory.write("keep", to: "-item.txt 2/keep", in: root)
        let fileSystem = try LocalFileSystem(root: root)

        let archive = try await fileSystem.compress(["-item.txt"], in: "")
        #expect(archive == "-item.txt 2.zip")
        let uppercase = "-item.txt 2.ZIP"
        try FileManager.default.moveItem(
            at: root.appendingPathComponent(archive), to: root.appendingPathComponent(uppercase)
        )
        let extracted = try await fileSystem.extract(uppercase)
        #expect(extracted == "-item.txt 2 2")
        #expect(try read("\(extracted)/-item.txt", in: root) == "source")
        #expect(try read("-item.txt.zip", in: root) == "occupied")
        #expect(try read("-item.txt 2/keep", in: root) == "keep")
        try expectNoStaging(in: root)
    }

    /// Archives people have: from Finder, with its __MACOSX folder, and from the zip command.
    @Test(arguments: [
        ["/usr/bin/ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", "写真", "made.zip"],
        ["/usr/bin/zip", "-qr", "made.zip", "写真"],
    ])
    func extractsArchivesMadeByOtherTools(_ command: [String]) async throws {
        let root = try TestDirectory.make("archive-tools")
        let file = try TestDirectory.write("one", to: "写真/メモ.txt", in: root)
        #expect(setxattr(file.path, "com.example.note", "x", 1, 0, 0) == 0)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command[0])
        process.arguments = Array(command.dropFirst())
        process.currentDirectoryURL = root
        try process.run()
        process.waitUntilExit()

        let extracted = try await LocalFileSystem(root: root).extract("made.zip")
        #expect(extracted == "made")
        #expect(try read("made/写真/メモ.txt", in: root) == "one")
        try expectNoStaging(in: root)
    }

    @Test
    func archivesSelectedEntriesWithJapaneseNamesAndEmptyFolders() async throws {
        let root = try TestDirectory.make("archive-round-trip")
        let composed = "ガ.txt"
        let decomposed = "ハ\u{3099}.txt"
        let file = try TestDirectory.write("one", to: "parent/\(composed)", in: root)
        try TestDirectory.write("two", to: "parent/\(decomposed)", in: root)
        try TestDirectory.write("existing", to: "parent/Archive.zip", in: root)
        let parent = root.appendingPathComponent("parent")
        try FileManager.default.createDirectory(
            at: parent.appendingPathComponent("空フォルダ"), withIntermediateDirectories: false
        )
        let fork = Array("resource fork".utf8)
        let attrResult = fork.withUnsafeBytes { bytes in
            setxattr(file.path, "com.apple.ResourceFork", bytes.baseAddress, bytes.count, 0, 0)
        }
        try #require(attrResult == 0)
        let fileSystem = try LocalFileSystem(root: root)

        let archive = try await fileSystem.compress([composed, decomposed, "空フォルダ"], in: "parent")
        #expect(archive == "Archive 2.zip")
        let entries = try LocalFileSystemArchiveZip.read(
            parent.appendingPathComponent(archive), limits: .init(), check: {}
        )
        #expect(Set(entries.keys) == [composed, decomposed.precomposedStringWithCanonicalMapping, "空フォルダ"])
        #expect(entries.keys.allSatisfy { !$0.contains("__MACOSX") && !$0.contains("._") })

        let extracted = try await fileSystem.extract("parent/\(archive)")
        #expect(extracted == "Archive 2")
        let destination = parent.appendingPathComponent(extracted)
        #expect(try read(composed, in: destination) == "one")
        #expect(try read(decomposed, in: destination) == "two")
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: destination.appendingPathComponent("空フォルダ").path)
                .isEmpty)
        #expect(try read("Archive.zip", in: parent) == "existing")
        try expectNoStaging(in: parent)
    }

    @Test
    func compressionAndExtractionFailuresLeaveExistingFiles() async throws {
        let root = try TestDirectory.make("archive-failure")
        try TestDirectory.write("source", to: "item", in: root)
        try TestDirectory.write("existing", to: "item.zip", in: root)
        try TestDirectory.write("bad archive", to: "bad.zip", in: root)
        try TestDirectory.write("keep", to: "bad/keep", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"), withDestinationURL: root.appendingPathComponent("item")
        )
        try #require(mkfifo(root.appendingPathComponent("special").path, 0o600) == 0)
        let fileSystem = try LocalFileSystem(root: root)
        let expected = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()

        #expect(await archiveError { try await fileSystem.compress([], in: "") } == .invalidName)
        try expectContents(expected, in: root)
        #expect(await archiveError { try await fileSystem.compress(["special"], in: "") } == .invalidSource)
        try expectContents(expected, in: root)
        #expect(await archiveError { try await fileSystem.compress(["item", "missing"], in: "") } == .notFound)
        try expectContents(expected, in: root)
        #expect(await archiveError { try await fileSystem.compress(["link"], in: "") } == .unsafePath)
        try expectContents(expected, in: root)
        #expect(await archiveError { try await fileSystem.extract("item") } == .invalidName)
        try expectContents(expected, in: root)
        #expect(await archiveError { try await fileSystem.extract("bad.zip") } == .invalidArchive)
        try expectContents(expected, in: root)
        #expect(try read("bad/keep", in: root) == "keep")

        let limits = LocalFileSystemArchiveLimits(maxNameAttempts: 1)
        #expect(
            await archiveError { try await fileSystem.compress(["item"], in: "", archiveLimits: limits) }
                == .alreadyExists
        )
        try expectContents(expected, in: root)
        #expect(try read("item.zip", in: root) == "existing")
    }

    @Test
    func cancellationAndDeadlineLeaveNoStaging() async throws {
        let root = try TestDirectory.make("archive-cancel")
        try TestDirectory.write("source", to: "item", in: root)
        let fileSystem = try LocalFileSystem(root: root)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await fileSystem.compress(["item"], in: "")
        }
        #expect(await archiveError { try await task.value } == .cancelled)
        try expectContents(["item"], in: root)

        let limits = LocalFileSystemArchiveLimits(duration: .zero)
        #expect(
            await archiveError { try await fileSystem.compress(["item"], in: "", archiveLimits: limits) } == .timedOut
        )
        try expectContents(["item"], in: root)
    }

    @Test(arguments: [
        "truncated", "encrypted", "link", "traversal", "combining slash", "absolute", "collision", "lying size",
    ])
    func hostileArchivesLeaveNoExtractionFolder(_ kind: String) async throws {
        let root = try TestDirectory.make("archive-hostile")
        var limits = LocalFileSystemArchiveLimits()
        let bytes: Data
        switch kind {
        case "truncated":
            bytes = Data(ArchiveZipFixture.make([.init(name: "file")]).dropLast())
        case "encrypted":
            bytes = ArchiveZipFixture.make([.init(name: "file", flags: 1)])
        case "link":
            bytes = ArchiveZipFixture.make([.init(name: "link", data: Data("target".utf8), unixMode: 0o120777)])
        case "traversal":
            bytes = ArchiveZipFixture.make([.init(name: "../outside")])
        case "combining slash":
            bytes = ArchiveZipFixture.make([.init(name: "../\u{0301}outside")])
        case "absolute":
            bytes = ArchiveZipFixture.make([.init(name: root.appendingPathComponent("outside").path)])
        case "collision":
            bytes = ArchiveZipFixture.make([.init(name: "File"), .init(name: "file")])
        default:
            // Raw deflate of 256 bytes, with a matching CRC and a false length.
            bytes = ArchiveZipFixture.make([
                .init(
                    name: "file", data: Data([75, 76, 28, 217, 0, 0]), method: 8,
                    uncompressedSize: 1, crc: 0xb07d_3659
                )
            ])
            limits.maxEntryBytes = 16
        }
        let archive = root.appendingPathComponent("bad.zip")
        try bytes.write(to: archive)
        if kind == "lying size" {
            let promised = try LocalFileSystemArchiveZip.read(archive, limits: limits, check: {})
            #expect(promised == ["file": .file(1)])
        }
        let fileSystem = try LocalFileSystem(root: root)
        let error = await archiveError { try await fileSystem.extract("bad.zip", archiveLimits: limits) }
        #expect(error == .invalidArchive || (kind == "lying size" && error == .tooLarge))
        try expectContents(["bad.zip"], in: root)
    }

    @Test
    func loweringArchiveLimitsLeavesNoExtractionFolder() async throws {
        let root = try TestDirectory.make("archive-limits")
        let bytes = ArchiveZipFixture.make([
            .init(name: "dir/first", data: Data("123456".utf8)),
            .init(name: "second", data: Data("abcdef".utf8)),
        ])
        try bytes.write(to: root.appendingPathComponent("limits.zip"))
        let fileSystem = try LocalFileSystem(root: root)
        let settings: [LocalFileSystemArchiveLimits] = [
            .init(maxEntries: 1),
            .init(maxArchiveBytes: UInt64(bytes.count - 1)),
            .init(maxEntryCompressedBytes: 5),
            .init(maxEntryBytes: 5),
            .init(maxTotalBytes: 11),
            .init(maxPathBytes: 8),
            .init(maxComponentBytes: 5),
            .init(maxDepth: 1),
            .init(maxCompressionRatio: 0),
        ]

        for limits in settings {
            #expect(
                await archiveError { try await fileSystem.extract("limits.zip", archiveLimits: limits) } == .tooLarge
            )
            try expectContents(["limits.zip"], in: root)
        }
    }

    private func read(_ path: String, in root: URL) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func expectContents(_ expected: [String], in folder: URL) throws {
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == expected)
    }

    private func expectNoStaging(in folder: URL) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names.allSatisfy { !$0.hasPrefix(".archive-") })
    }

    private func archiveError(_ run: () async throws -> String) async -> FilesError.Code? {
        do {
            _ = try await run()
            return nil
        } catch let error as FilesError {
            return error.code
        } catch {
            Issue.record(error)
            return nil
        }
    }
}
