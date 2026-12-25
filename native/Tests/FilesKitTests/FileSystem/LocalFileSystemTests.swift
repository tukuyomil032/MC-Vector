// SPDX-License-Identifier: MIT

import Darwin
import Dispatch
import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemTests {
    @Test
    func listsFoldersFirstAndCountsHiddenChildrenAndLinks() async throws {
        let root = try TestDirectory.make()
        try TestDirectory.write("abc", to: "z-folder/.hidden", in: root)
        try TestDirectory.write("abc", to: "z-folder/child", in: root)
        try TestDirectory.write("abc", to: "A.txt", in: root)
        try TestDirectory.write("abc", to: "b.txt", in: root)
        try TestDirectory.write("abc", to: ".hidden", in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("z-folder/link"),
            withDestinationURL: root
        )
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("link"),
            withDestinationURL: root.appendingPathComponent("z-folder")
        )
        let files = try LocalFileSystem(root: root)
        let entries = try await files.list("")
        #expect(entries.map(\.name) == ["z-folder", ".hidden", "A.txt", "b.txt", "link"])
        #expect(entries[0].isDirectory)
        #expect(entries[0].size == 0)
        #expect(entries[0].childCount == 3)
        #expect(entries[2].created != nil)
        #expect(entries[2].size == 3)
        #expect(!entries[4].isDirectory)
        #expect(entries[4].childCount == nil)
    }

    @Test
    func creationAndRenamingPreserveExistingEntries() async throws {
        let root = try TestDirectory.make()
        let files = try LocalFileSystem(root: root)
        let original = try TestDirectory.write("keep", to: "same", in: root)
        try await files.create(" folder ", in: "", isDirectory: true)
        try await files.create(" file ", in: "folder", isDirectory: false)
        try await files.create("existing", in: "folder", isDirectory: false)
        await expectFileError(.alreadyExists) { try await files.create("same", in: "", isDirectory: false) }
        await expectFileError(.alreadyExists) { try await files.create("folder", in: "", isDirectory: true) }
        await expectFileError(.alreadyExists) { try await files.rename("folder/file", to: "existing") }
        #expect(try Data(contentsOf: original) == Data("keep".utf8))
        #expect(try await files.list("folder").map(\.name) == ["existing", "file"])
    }

    @Test
    func exclusiveCreationAllowsOnlyOneWinner() async throws {
        let files = try LocalFileSystem(root: TestDirectory.make())
        let other = try LocalFileSystem(root: #require(try files.localURL("")))
        let results = await withTaskGroup(of: FilesError.Code?.self) { group in
            for provider in [files, other] {
                group.addTask {
                    do {
                        try await provider.create("new", in: "", isDirectory: false)
                        return nil
                    } catch let error as FilesError {
                        return error.code
                    } catch {
                        return .failed
                    }
                }
            }
            return await group.reduce(into: [FilesError.Code?]()) { $0.append($1) }
        }
        #expect(results.filter { $0 == nil }.count == 1)
        #expect(results.filter { $0 == .alreadyExists }.count == 1)
    }

    @Test
    func caseOnlyRenameUpdatesTheDirectoryEntry() async throws {
        let root = try TestDirectory.make()
        try TestDirectory.write("original", to: "lower.txt", in: root)
        let files = try LocalFileSystem(root: root)
        try await files.rename("lower.txt", to: "LOWER.txt")
        #expect(try await files.list("").map(\.name) == ["LOWER.txt"])
        #expect(try Data(contentsOf: root.appendingPathComponent("LOWER.txt")) == Data("original".utf8))
    }

    @Test
    func caseOnlyFolderRenameKeepsItsContents() async throws {
        let root = try TestDirectory.make()
        try TestDirectory.write("original", to: "folder/item", in: root)
        let files = try LocalFileSystem(root: root)
        try await files.rename("folder", to: "Folder")
        #expect(try await files.list("").map(\.name) == ["Folder"])
        #expect(try await files.list("Folder").map(\.name) == ["item"])
    }

    @Test
    func renameRefusesASeparateHardLink() async throws {
        let root = try TestDirectory.make()
        let source = try TestDirectory.write("original", to: "item", in: root)
        let destination = root.appendingPathComponent("alias")
        try FileManager.default.linkItem(at: source, to: destination)
        let files = try LocalFileSystem(root: root)
        await expectFileError(.alreadyExists) { try await files.rename("item", to: "alias") }
        #expect(try await files.list("").map(\.name) == ["alias", "item"])
    }

    @Test
    func mutationRefusesLinksAtSourceAndDestination() async throws {
        let root = try TestDirectory.make()
        let outside = try TestDirectory.make()
        try TestDirectory.write("keep", to: "file", in: outside)
        try TestDirectory.write("move", to: "file", in: root)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
        let files = try LocalFileSystem(root: root)
        await expectFileError(.unsafePath) { _ = try await files.list("link") }
        await expectFileError(.unsafePath) { try await files.create("new", in: "link", isDirectory: false) }
        await expectFileError(.unsafePath) { try await files.rename("link/file", to: "new") }
        await expectFileError(.unsafePath) { try await files.rename("file", to: "link") }
        await expectFileError(.unsafePath) { try await files.move(["file"], to: "link") }
        #expect(try await files.list("").map(\.name) == ["file", "link"])
    }

    @Test
    func specialFilesAreSkippedBySizeAndRefusedByMutations() async throws {
        let root = try TestDirectory.make()
        let fifo = root.appendingPathComponent("fifo")
        try #require(mkfifo(fifo.path, 0o600) == 0)
        let files = try LocalFileSystem(root: root)
        #expect(try await files.folderSize("") == FolderSize(bytes: 0, complete: false))
        await expectFileError(.invalidSource) { try await files.rename("fifo", to: "other") }
        await expectFileError(.invalidSource) { try await files.delete(["fifo"]) }
    }

    @Test(arguments: ["ガラス.txt", "カ\u{3099}ラス.txt"])
    func preservesJapaneseNames(_ name: String) async throws {
        let files = try LocalFileSystem(root: TestDirectory.make())
        try await files.create(name, in: "", isDirectory: false)
        #expect(try await files.list("").map(\.name) == [name])
        try await files.rename(name, to: "新しい-" + name)
        try await files.delete(["新しい-" + name])
        #expect(try await files.list("").isEmpty)
    }

    @Test
    func movesNeverReplaceAndRejectMovingIntoTheSource() async throws {
        let root = try TestDirectory.make()
        let files = try LocalFileSystem(root: root)
        try TestDirectory.write("original", to: "item", in: root)
        let existing = try TestDirectory.write("existing", to: "folder/item", in: root)
        try TestDirectory.write("leaf", to: "folder/child/leaf", in: root)
        try await files.move(["item"], to: "")
        await expectFileError(.alreadyExists) { try await files.move(["item"], to: "folder") }
        await expectFileError(.invalidName) { try await files.move(["folder"], to: "folder") }
        await expectFileError(.invalidName) { try await files.move(["folder"], to: "folder/child") }
        #expect(try Data(contentsOf: existing) == Data("existing".utf8))
        try await files.move(["item"], to: "folder/child")
        #expect(try await files.list("folder/child").map(\.name) == ["item", "leaf"])
    }

    @Test
    func batchMoveKeepsEarlierSuccesses() async throws {
        let root = try TestDirectory.make()
        let files = try LocalFileSystem(root: root)
        try await files.create("target", in: "", isDirectory: true)
        try TestDirectory.write("original", to: "first", in: root)
        await expectFileError(.notFound) { try await files.move(["first", "missing"], to: "target") }
        #expect(try await files.list("target").map(\.name) == ["first"])
    }

    @Test
    func deleteRefusesTheRootAndDoesNotFollowLinks() async throws {
        let root = try TestDirectory.make()
        let outside = try TestDirectory.make()
        let preserved = try TestDirectory.write("keep", to: "preserved", in: outside)
        try TestDirectory.write("x", to: "tree/leaf", in: root)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("tree/link"),
            withDestinationURL: outside
        )
        let files = try LocalFileSystem(root: root)
        await expectFileError(.invalidName) { try await files.delete([""]) }
        await expectFileError(.unsafePath) { try await files.delete(["link"]) }
        await expectFileError(.unsafePath) { try await files.delete(["link/preserved"]) }
        await expectFileError(.notFound) { try await files.delete(["missing"]) }
        try await files.delete(["tree"])
        #expect(try await files.list("").map(\.name) == ["link"])
        #expect(try Data(contentsOf: preserved) == Data("keep".utf8))
    }

    @Test
    func measuresRegularFilesAndReportsSkippedEntries() async throws {
        let root = try TestDirectory.make()
        try TestDirectory.write("12345", to: ".hidden", in: root)
        try TestDirectory.write("123", to: "sub/file", in: root)
        let files = try LocalFileSystem(root: root)
        #expect(try await files.folderSize("") == FolderSize(bytes: 8, complete: true))
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("sub/link"),
            withDestinationURL: root
        )
        #expect(try await files.folderSize("") == FolderSize(bytes: 8, complete: false))
        await expectFileError(.unsafePath) { _ = try await files.folderSize("sub/link") }
    }

    @Test
    func reportsAnExpiredSizeBudgetWithoutWaiting() async throws {
        let root = try TestDirectory.make()
        try TestDirectory.write("12345", to: "file", in: root)
        var limits = LocalFileSystem.Limits()
        limits.folderSizeDuration = .zero
        let files = try LocalFileSystem(root: root, limits: limits)
        #expect(try await files.folderSize("") == FolderSize(bytes: 0, complete: false))
    }

    @Test
    func cancelledTaskDoesNotStartAFileOperation() async throws {
        let root = try TestDirectory.make()
        let files = try LocalFileSystem(root: root)
        await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await expectFileError(.cancelled) { try await files.create("cancelled", in: "", isDirectory: false) }
        }.value
        #expect(try await files.list("").isEmpty)
    }

    @Test
    func cancellationReachesBlockingWork() async throws {
        let files = try LocalFileSystem(root: TestDirectory.make())
        let (started, signalStarted) = AsyncStream<Void>.makeStream()
        let release = DispatchSemaphore(value: 0)
        let work = Task {
            try await files.perform { cancellation in
                signalStarted.yield(())
                signalStarted.finish()
                guard release.wait(timeout: .now() + .seconds(1)) == .success else {
                    throw FilesError(.failed, detail: "The test did not release the queue.")
                }
                try cancellation.check()
            }
        }
        for await _ in started {
            work.cancel()
            release.signal()
        }
        await expectFileError(.cancelled) { try await work.value }
    }

    private func expectFileError(_ code: FilesError.Code, _ operation: () async throws -> Void) async {
        do {
            try await operation()
            Issue.record("Expected a file error with code \(code)")
        } catch let error as FilesError {
            #expect(error.code == code)
            #expect(!error.detail.isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
