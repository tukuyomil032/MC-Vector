// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FileIconView")
struct FileIconViewTests {
    @Test func foldersAndFilesFollowTheirOwnSetting() {
        #expect(FileIconView.style(nil, isDirectory: true, files: .simple, folders: .color) == .color)
        #expect(FileIconView.style(nil, isDirectory: false, files: .simple, folders: .color) == .simple)
    }

    @Test(arguments: FileIconStyle.allCases)
    func aFixedStyleWins(fixed: FileIconStyle) {
        for isDirectory in [true, false] {
            #expect(FileIconView.style(fixed, isDirectory: isDirectory, files: .color, folders: .color) == fixed)
            #expect(FileIconView.style(fixed, isDirectory: isDirectory, files: .simple, folders: .simple) == fixed)
        }
    }
}
