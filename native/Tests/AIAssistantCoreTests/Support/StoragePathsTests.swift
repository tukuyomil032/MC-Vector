// SPDX-License-Identifier: AGPL-3.0-only
// Part of a modified version of Droppy Code (see NOTICE.md).
// Modified for MC-Vector (2026-12): Tests for the default storage location. Not the original Droppy Code.
import Foundation
import Testing

@testable import AIAssistantCore

struct StoragePathsTests {
    @Test func defaultStorageSitsBesideMCVectorsDataNotInTheWorkingDirectory() {
        guard ProcessInfo.processInfo.environment["ASSISTANT_LAB_STORAGE"] == nil else { return }
        let path = StoragePaths.root.standardizedFileURL.path
        #expect(path.contains("/Application Support/com.tukuyomi032.mcvector"))
        #expect(StoragePaths.root.lastPathComponent == "assistant-files")
        #expect(!path.hasPrefix(FileManager.default.currentDirectoryPath + "/.build"))
    }

    @Test func wallpaperFilesLiveInsideTheRoot() {
        #expect(
            StoragePaths.wallpaperDirectory.deletingLastPathComponent().standardizedFileURL
                == StoragePaths.root.standardizedFileURL)
    }
}
