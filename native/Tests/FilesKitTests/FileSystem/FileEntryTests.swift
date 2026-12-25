// SPDX-License-Identifier: MIT

import Foundation
import Testing

@testable import FilesKit

@Suite struct FileEntryTests {
    @Test func namesStartingWithADotAreHidden() {
        #expect(FileEntry(name: ".env", isDirectory: false, modified: .now).isHidden)
        #expect(!FileEntry(name: "a.env", isDirectory: false, modified: .now).isHidden)
    }

    @Test func sortingIgnoresCaseAndPutsMissingValuesFirst() {
        let bare = FileEntry(name: "README.md", isDirectory: false, modified: .now)
        let full = FileEntry(name: "docs", isDirectory: true, modified: .now, created: .now, childCount: 0)
        #expect(bare.sortName == "readme.md")
        #expect(bare.sortCreated < full.sortCreated)
        #expect(bare.sortChildCount < full.sortChildCount)
    }
}
