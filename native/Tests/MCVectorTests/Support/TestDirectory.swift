// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Folders for tests, inside native/.build/test-data (REPO-002: nothing the
/// tests make lands outside native/.build). One folder per test process;
/// folders of runs older than an hour are removed when the first one is made
/// (a run going on beside this one keeps its own).
enum TestDirectory {
    /// native/, found from this file: native/Tests/MCVectorTests/Support/TestDirectory.swift.
    static let nativeDirectory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    /// This process's folder.
    static let run: URL = {
        let base = nativeDirectory.appendingPathComponent(".build/test-data", isDirectory: true)
        let old =
            (try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for folder in old {
            let modified = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, modified < Date(timeIntervalSinceNow: -3600) {
                try? FileManager.default.removeItem(at: folder)
            }
        }
        let run = base.appendingPathComponent("run-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? FileManager.default.createDirectory(at: run, withIntermediateDirectories: true)
        return run.resolvingSymlinksInPath().standardizedFileURL
    }()

    /// A new empty folder of its own.
    static func make(_ name: String = "dir") throws -> URL {
        let directory = run.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes `text` to `name` inside `directory`, making folders on the way.
    @discardableResult
    static func write(_ text: String, to name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }
}
