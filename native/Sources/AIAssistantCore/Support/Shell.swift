// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): Kept CLI path resolution only; removed shell commands and Git support. Not the original Droppy Code.
import Foundation

enum LoginEnvironment {
    static var homeDirectory: String { FileManager.default.homeDirectoryForCurrentUser.path }
    static var current: [String: String] {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = augmentedPath(environment["PATH"])
        environment["CLAUDECODE"] = nil
        return environment
    }
    static var isLoaded: Bool { true }
    static func load() async {}
    static func which(_ name: String, in environment: [String: String]? = nil) -> URL? {
        let fileManager = FileManager.default
        if name.contains("/") {
            let path = (name as NSString).expandingTildeInPath
            return fileManager.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        let path = (environment ?? current)["PATH"] ?? augmentedPath(nil)
        for directory in path.split(separator: ":") {
            let candidate = URL(fileURLWithPath: String(directory)).appendingPathComponent(name)
            if fileManager.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    static func augmentedPath(_ path: String?) -> String {
        let home = homeDirectory
        var entries = (path ?? "").split(separator: ":").map(String.init)
        let common = [
            "/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "\(home)/.local/bin",
            "\(home)/.bun/bin", "\(home)/.cargo/bin", "\(home)/.npm-global/bin", "\(home)/.volta/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin",
        ]
        for directory in common where !entries.contains(directory) {
            entries.append(directory)
        }
        return entries.joined(separator: ":")
    }

}
