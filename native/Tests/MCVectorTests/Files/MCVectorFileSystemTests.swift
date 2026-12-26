// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import MCVectorCore
import Testing

@testable import MCVector

/// FilesKit's own LocalFileSystem and the app's core must act alike, so the
/// Files view behaves the same on both. Each case runs the same steps on both
/// and compares what they returned, how they failed and what is on disk.
@Suite("MCVectorFileSystem")
struct MCVectorFileSystemTests {
    /// One folder to work in: `base` is its path from the provider's root.
    struct Workspace {
        let files: any ArchivingFileSystem
        let base: String
        let url: URL

        func path(_ name: String) -> String { "\(base)/\(name)" }

        func write(_ text: String, to name: String) throws {
            try TestDirectory.write(text, to: name, in: url)
        }

        /// A step's result as text. An error is "failed", with its code when
        /// both providers tell it.
        func attempt(_ step: () async throws -> String) async -> String {
            do {
                return try await step()
            } catch let error as FilesError {
                let shared: Set<FilesError.Code> = [.alreadyExists, .invalidName]
                return shared.contains(error.code) ? "failed: \(error.code.rawValue)" : "failed"
            } catch {
                return "unexpected error type: \(error)"
            }
        }

        /// Every path below the folder with a file's text, hidden leftovers included.
        func tree() throws -> [String] {
            let names = try FileManager.default.subpathsOfDirectory(atPath: url.path).sorted()
            return names.map { name in
                let file = url.appendingPathComponent(name)
                if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil {
                    return "\(name) -> link"
                }
                var isDirectory: ObjCBool = false
                FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory)
                if isDirectory.boolValue { return "\(name)/" }
                if file.pathExtension == "zip" { return "\(name) (archive)" }
                return "\(name): \((try? String(contentsOf: file, encoding: .utf8)) ?? "?")"
            }
        }
    }

    typealias Steps = (Workspace) async throws -> [String]

    /// Runs the steps on the core and on LocalFileSystem; returns the shared outcome.
    @discardableResult
    private func same(
        _ name: String, sourceLocation: SourceLocation = #_sourceLocation, _ steps: Steps
    ) async throws -> [String] {
        let managed = try TestCore.workspace("contract-\(name)")
        let core = Workspace(
            files: MCVectorFileSystem(serverID: TestCore.serverID), base: managed.relative, url: managed.url)
        let root = try TestDirectory.make("contract-\(name)")
        let folder = root.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let local = Workspace(files: try LocalFileSystem(root: root), base: "work", url: folder)

        let expected = try await steps(core) + core.tree()
        let actual = try await steps(local) + local.tree()
        #expect(actual == expected, "LocalFileSystem differs from the core", sourceLocation: sourceLocation)
        return expected
    }

    @Test func listingsAgreeOnOrderAndDetails() async throws {
        let outcome = try await same("list") { work in
            for name in ["b.txt", "A.txt", "Zeta/inner.txt", "alpha/one", "alpha/two", ".hidden", "が.txt"] {
                try work.write(name, to: name)
            }
            return try await work.files.list(work.base).map {
                "\($0.name) \($0.isDirectory) \($0.isDirectory ? 0 : $0.size) \($0.childCount.map(String.init) ?? "-")"
            }
        }
        #expect(outcome.contains("alpha true 0 2"))
    }

    @Test func badNamesAreRefusedAlike() async throws {
        let names = [
            "", " ", ".", "..", "a/b", "a\\b", "a:b", "a\nb", "a\u{7f}", String(repeating: "x", count: 256),
            String(repeating: "あ", count: 86), " trimmed ", "ok.txt", String(repeating: "y", count: 255),
        ]
        let outcome = try await same("names") { work in
            var results: [String] = []
            for name in names {
                results.append(
                    await work.attempt {
                        try await work.files.create(name, in: work.base, isDirectory: false)
                        return "created"
                    })
            }
            return results
        }
        #expect(outcome.prefix(11).allSatisfy { $0.hasPrefix("failed") })
        #expect(outcome[12] == "created")
    }

    @Test func nothingIsOverwritten() async throws {
        let outcome = try await same("overwrite") { work in
            try work.write("one", to: "one.txt")
            try work.write("two", to: "two.txt")
            try work.write("inside", to: "folder/one.txt")
            return [
                await work.attempt {
                    try await work.files.create("one.txt", in: work.base, isDirectory: false)
                    return "created"
                },
                await work.attempt {
                    try await work.files.rename(work.path("one.txt"), to: "two.txt")
                    return "renamed"
                },
                await work.attempt {
                    try await work.files.move([work.path("one.txt")], to: work.path("folder"))
                    return "moved"
                },
            ]
        }
        #expect(outcome.prefix(3).allSatisfy { $0.hasPrefix("failed") })
        #expect(outcome.contains("folder/one.txt: inside"))
    }

    @Test func renamingAndMovingAgree() async throws {
        let outcome = try await same("move") { work in
            try work.write("x", to: "readme.txt")
            try work.write("y", to: "a/b/deep.txt")
            return [
                await work.attempt {
                    try await work.files.rename(work.path("readme.txt"), to: "README.txt")
                    return "case only"
                },
                await work.attempt {
                    try await work.files.move([work.path("a")], to: work.path("a/b"))
                    return "into itself"
                },
                await work.attempt {
                    try await work.files.move([work.path("a/b")], to: work.base)
                    return "moved up"
                },
                await work.attempt {
                    try await work.files.rename(work.path("missing"), to: "x")
                    return "renamed nothing"
                },
            ]
        }
        #expect(outcome[0] == "case only")
        #expect(outcome[1].hasPrefix("failed"))
        #expect(outcome.contains("b/deep.txt: y"))
    }

    @Test func copiesAreNumberedAlike() async throws {
        try await same("duplicate") { work in
            for name in ["notes.txt", "archive.tar.gz", ".env", "no-extension", "dir/file"] {
                try work.write(name, to: name)
            }
            var results: [String] = []
            for _ in 0..<3 {
                results += try await work.files.duplicate(
                    ["notes.txt", "archive.tar.gz", ".env", "no-extension", "dir"], in: work.base)
            }
            return results
        }
    }

    @Test func pathsOutsideTheRootAndLinksAreRefused() async throws {
        try await same("links") { work in
            try work.write("target", to: "real/file.txt")
            try FileManager.default.createSymbolicLink(
                at: work.url.appendingPathComponent("link"),
                withDestinationURL: work.url.appendingPathComponent("real"))
            return [
                await work.attempt { try await "\(work.files.list("../").count)" },
                await work.attempt { try await "\(work.files.list("/etc").count)" },
                await work.attempt { try await "\(work.files.list(work.path("link")).count)" },
                await work.attempt {
                    try await work.files.create("new.txt", in: work.path("link"), isDirectory: false)
                    return "created through a link"
                },
                await work.attempt {
                    try await work.files.delete(["../outside"])
                    return "deleted outside"
                },
            ]
        }
    }

    @Test func importsAgreeAndLeaveNothingBehind() async throws {
        let sources = try TestDirectory.make("contract-sources")
        try TestDirectory.write("one", to: "one.txt", in: sources)
        try TestDirectory.write("deep", to: "tree/a/deep.txt", in: sources)
        try TestDirectory.write("kept", to: "bad/kept.txt", in: sources)
        try FileManager.default.createSymbolicLink(
            at: sources.appendingPathComponent("bad/link"), withDestinationURL: sources)
        try await same("import") { work in
            func add(_ names: String...) async -> String {
                await work.attempt {
                    try await work.files.importItems(names.map(sources.appendingPathComponent), to: work.base)
                    return "imported"
                }
            }
            return [await add("one.txt", "tree"), await add("one.txt"), await add("bad"), await add("missing")]
        }
    }

    @Test func archivesRoundTripAlike() async throws {
        let outcome = try await same("zip") { work in
            try work.write("日本", to: "設定/日本語.txt")
            try work.write("b", to: "b.txt")
            try FileManager.default.createDirectory(
                at: work.url.appendingPathComponent("empty"), withIntermediateDirectories: true)
            try work.write("not a zip", to: "broken.zip")
            let one = try await work.files.compress(["設定"], in: work.base)
            let several = try await work.files.compress(["設定", "b.txt", "empty"], in: work.base)
            let empty = try await work.files.compress(["empty"], in: work.base)
            return [
                one, several, empty, try await work.files.extract(work.path(one)),
                try await work.files.extract(work.path(several)),
                try await work.files.extract(work.path(empty)),
                await work.attempt { try await work.files.extract(work.path("broken.zip")) },
            ]
        }
        #expect(outcome[6].hasPrefix("failed"))
    }

    @Test func sizesAndDeletionAgree() async throws {
        try await same("size") { work in
            try work.write("12345", to: "folder/a")
            try work.write("123", to: "folder/deep/b")
            let size = try await work.files.folderSize(work.path("folder"))
            try await work.files.delete([work.path("folder")])
            let missing = await work.attempt {
                try await work.files.delete([work.path("folder")])
                return "deleted nothing"
            }
            return ["\(size.bytes) \(size.complete)", missing]
        }
    }

    @Test func localURLsPointIntoTheServerFolder() throws {
        // Starts the core: alone or first, nothing else has done it yet.
        _ = try TestCore.dataDirectory()
        let files = MCVectorFileSystem(serverID: TestCore.serverID)
        let url = try #require(try files.localURL("server.properties"))
        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(throws: FilesError.self) { try files.localURL("../outside") }
    }

    @Test func coreErrorsKeepTheAppsText() {
        let codes: [(String, FilesError.Code)] = [
            ("files.already_exists", .alreadyExists), ("files.invalid_name", .invalidName),
            ("files.too_large", .tooLarge), ("backup.corrupt_archive", .invalidArchive), ("other", .failed),
        ]
        for (code, expected) in codes {
            let error = CoreError(code: code, message: "details", retryable: false)
            let translated = FilesError(error)
            #expect(translated.code == expected)
            #expect(translated.message == error.uiText)
            #expect(translated.detail == "\(code): details")
        }
    }
}
