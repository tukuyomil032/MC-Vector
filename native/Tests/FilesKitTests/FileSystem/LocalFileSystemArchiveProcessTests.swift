// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite
struct LocalFileSystemArchiveProcessTests {
    @Test
    func copiesAbsolutePathsAndRunsCallbacks() throws {
        let root = try TestDirectory.make("archive-process-copy")
        let source = try TestDirectory.write("payload", to: "source.txt", in: root)
        let destination = root.appendingPathComponent("copy.txt")
        var checkCount = 0
        var monitorCount = 0

        try LocalFileSystemArchiveProcess.run(
            [source.path, destination.path],
            failure: .invalidArchive,
            check: { checkCount += 1 },
            monitor: { monitorCount += 1 }
        )

        #expect(try String(contentsOf: destination, encoding: .utf8) == "payload")
        #expect(checkCount >= 2)
        #expect(monitorCount >= 2)
    }

    @Test
    func callbackErrorsArePreservedAfterTheChildStarts() throws {
        let root = try TestDirectory.make("archive-process-cancel")
        let source = try TestDirectory.write("payload", to: "source.txt", in: root)
        let destination = root.appendingPathComponent("copy.txt")
        var checkCount = 0

        do {
            try LocalFileSystemArchiveProcess.run(
                [source.path, destination.path],
                failure: .invalidArchive,
                check: {
                    checkCount += 1
                    if checkCount == 2 {
                        throw FilesError(.cancelled, detail: "The test cancelled the child process.")
                    }
                },
                monitor: {}
            )
            Issue.record("Expected the check callback to stop the archive utility")
        } catch let error as FilesError {
            #expect(error.code == .cancelled)
            #expect(checkCount == 2)
        }
    }

    @Test
    func monitorErrorsArePreservedAfterTheChildStarts() throws {
        let root = try TestDirectory.make("archive-process-limit")
        let source = try TestDirectory.write("payload", to: "source.txt", in: root)
        let destination = root.appendingPathComponent("copy.txt")
        var monitorCount = 0

        do {
            try LocalFileSystemArchiveProcess.run(
                [source.path, destination.path],
                failure: .invalidArchive,
                check: {},
                monitor: {
                    monitorCount += 1
                    if monitorCount == 2 {
                        throw FilesError(.tooLarge, detail: "The test reached an extraction limit.")
                    }
                }
            )
            Issue.record("Expected the monitor callback to stop the archive utility")
        } catch let error as FilesError {
            #expect(error.code == .tooLarge)
            #expect(monitorCount == 2)
        }
    }

    @Test
    func failedArchiveMapsToInvalidArchive() throws {
        let root = try TestDirectory.make("archive-process-invalid")
        let archive = try TestDirectory.write("not an archive", to: "broken.zip", in: root)
        let destination = root.appendingPathComponent("extracted", isDirectory: true)

        do {
            try LocalFileSystemArchiveProcess.run(
                ["-x", "-k", archive.path, destination.path],
                failure: .invalidArchive,
                check: {},
                monitor: {}
            )
            Issue.record("Expected ditto to reject the invalid archive")
        } catch let error as FilesError {
            #expect(error.code == .invalidArchive)
            #expect(!error.detail.isEmpty)
        }
    }
}
