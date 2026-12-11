// SPDX-License-Identifier: AGPL-3.0-only
// Droppy Code by Jordy Spruit (Droppy), https://getdroppycode.app
// Copyright (c) 2026 Jordy Spruit (Droppy). Portions descend from T3 Code, Copyright (c) 2026 T3 Tools Inc. (MIT).
// Modified for MC-Vector (2026-12): exported shared UI support across modules; Default storage now sits in MC-Vector's Application Support folder (the lab overrides it by environment variable); removed capture routing. Not the original Droppy Code.
import Foundation

/// Storage locations that views need too; they live in Core because UI can't reach `Storage`.
public enum StoragePaths {
    /// The capture run's storage during a capture, otherwise Application Support.
    nonisolated static let root: URL = {
        let url: URL
        if let override = ProcessInfo.processInfo.environment["ASSISTANT_LAB_STORAGE"] {
            url = URL(fileURLWithPath: override, isDirectory: true).appendingPathComponent(
                AppInfo.name, isDirectory: true)
        } else {
            // Attachments and wallpapers live beside the other MC-Vector data, not in the working directory.
            let support =
                FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent(
                    "Library/Application Support", isDirectory: true)
            #if DEBUG
                let name = "com.tukuyomi032.mcvector.debug"
            #else
                let name = "com.tukuyomi032.mcvector"
            #endif
            url = support.appendingPathComponent(name, isDirectory: true).appendingPathComponent(
                "assistant-files", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()

    /// The user's window wallpaper, one file at a time.
    public nonisolated static let wallpaperDirectory: URL = directory("wallpaper")

    /// A folder under the root, created on first use.
    nonisolated static func directory(_ name: String) -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
