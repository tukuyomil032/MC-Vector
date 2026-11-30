// SPDX-License-Identifier: GPL-3.0-or-later

import Testing

@testable import MCVector

@Suite("FilesDetailPane")
struct FilesDetailPaneTests {
    @Test func infoShowsOnTheTargetedEntry() {
        #expect(FileInfoPopover.isShown(for: "a.yml", target: "a.yml", isEnabled: true))
    }

    @Test func otherEntriesAndEarlierColumnsDoNotShowIt() {
        #expect(!FileInfoPopover.isShown(for: "b.yml", target: "a.yml", isEnabled: true))
        #expect(!FileInfoPopover.isShown(for: "a.yml", target: nil, isEnabled: true))
        // An earlier column may hold an entry with the same name.
        #expect(!FileInfoPopover.isShown(for: "a.yml", target: "a.yml", isEnabled: false))
    }
}
