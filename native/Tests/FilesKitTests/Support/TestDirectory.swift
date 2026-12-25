// SPDX-License-Identifier: MIT

import Foundation

/// Folders for tests, all below the package's .build/test-data. One folder per
/// test process, removed by a later run once it is an hour old.
enum TestDirectory {
    /// The package folder, found from this file: Tests/FilesKitTests/Support/TestDirectory.swift.
    static let package = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static let run: URL = {
        let files = FileManager.default
        let base = package.appendingPathComponent(".build/test-data", isDirectory: true)
        let earlier =
            (try? files.contentsOfDirectory(at: base, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for folder in earlier where folder.lastPathComponent.hasPrefix("fileskit-") {
            let modified = try? folder.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if let modified, modified < Date(timeIntervalSinceNow: -3600) { try? files.removeItem(at: folder) }
        }
        let run = base.appendingPathComponent("fileskit-\(ProcessInfo.processInfo.processIdentifier)")
        try? files.createDirectory(at: run, withIntermediateDirectories: true)
        return run.resolvingSymlinksInPath().standardizedFileURL
    }()

    /// A new empty folder.
    static func make(_ name: String = "dir") throws -> URL {
        let directory = run.appendingPathComponent("\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// Writes `text` to `name` inside `directory`, making folders on the way.
    @discardableResult
    static func write(_ text: String, to name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        return url
    }
}
