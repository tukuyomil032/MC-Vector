// SPDX-License-Identifier: GPL-3.0-or-later

import MCVectorCore
import Testing

@testable import MCVector

@Suite("FilesListView")
@MainActor
struct FilesListViewTests {
    @Test func aFileShowsItsOwnSize() {
        let row = Fixtures.row("a.jar", size: 2_048)
        #expect(FilesListView.sizeText(row, folderSize: nil) == FilesListView.bytes(2_048))
    }

    @Test func aFolderWaitsForItsMeasurement() {
        #expect(FilesListView.sizeText(Fixtures.row("world", directory: true), folderSize: nil) == "…")
    }

    @Test func aMeasuredFolderShowsItsTotal() {
        let size = FolderSize(bytes: 10_000_000, complete: true)
        #expect(
            FilesListView.sizeText(Fixtures.row("world", directory: true), folderSize: size)
                == FilesListView.bytes(10_000_000))
    }

    @Test func aWalkThatStoppedEarlySaysThereIsMore() {
        let size = FolderSize(bytes: 10_000_000, complete: false)
        #expect(
            FilesListView.sizeText(Fixtures.row("world", directory: true), folderSize: size)
                == FilesListView.bytes(10_000_000) + "+")
    }

    @Test func byteCountsReadAsFileSizes() {
        // macOS writes 0 bytes as "Zero kB".
        #expect(!FilesListView.bytes(0).isEmpty)
        #expect(FilesListView.bytes(1_500_000).contains("1.5"))
        #expect(FilesListView.bytes(1_500_000) != FilesListView.bytes(1_500))
    }

    @Test func theActivityPopoverFollowsItsRow() {
        let model = FilesModel(serverID: "files-list-activity")
        let shown = model.isShowingActivity(on: "a.txt")
        #expect(!shown.wrappedValue)
        model.activity = FileActivity(anchor: .row("a.txt"), message: "m", state: .running)
        #expect(shown.wrappedValue)
        #expect(!model.isShowingActivity(on: "b.txt").wrappedValue)
    }

    @Test func dismissingAFinishedActivityClearsIt() {
        let model = FilesModel(serverID: "files-list-dismiss")
        model.activity = FileActivity(anchor: .row("a.txt"), message: "m", state: .done)
        model.isShowingActivity(on: "a.txt").wrappedValue = false
        #expect(model.activity == nil)
    }

    @Test func aRunningActivityStaysWhenDismissed() {
        let model = FilesModel(serverID: "files-list-running")
        model.activity = FileActivity(anchor: .row("a.txt"), message: "m", state: .running)
        model.isShowingActivity(on: "a.txt").wrappedValue = false
        #expect(model.activity != nil)
    }
}
