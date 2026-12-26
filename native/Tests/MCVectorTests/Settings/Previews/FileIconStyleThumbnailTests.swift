// SPDX-License-Identifier: GPL-3.0-or-later

import FilesKit
import Foundation
import Testing

@testable import MCVector

@Suite("FileIconStyleThumbnail")
struct FileIconStyleThumbnailTests {
    @Test func theFolderRowsAreThreeFolders() {
        #expect(FileIconStyleThumbnail.sampleNames(isDirectory: true) == ["world", "plugins", "logs"])
    }

    @Test func theFileRowsAreThreeFilesOfDifferentKinds() {
        let names = FileIconStyleThumbnail.sampleNames(isDirectory: false)
        #expect(names == ["server.properties", "bukkit.yml", "paper.jar"])
        #expect(Set(names.map { URL(fileURLWithPath: $0).pathExtension }).count == 3)
    }

    @Test func folderRowsHaveNoExtensionAndFileRowsDo() {
        for name in FileIconStyleThumbnail.sampleNames(isDirectory: true) {
            #expect(URL(fileURLWithPath: name).pathExtension.isEmpty, "\(name)")
        }
        for name in FileIconStyleThumbnail.sampleNames(isDirectory: false) {
            #expect(!URL(fileURLWithPath: name).pathExtension.isEmpty, "\(name)")
        }
    }
}
